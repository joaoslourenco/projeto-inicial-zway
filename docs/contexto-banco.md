# Contexto: banco de dados da ZWAY

> **Especificação oficial:** este documento + `area/data/mock.js` + `area/services/api.js`.
> Quando houver diferença entre eles, **o código (`mock.js` e `api.js`) vale** e a diferença deve ser comunicada.
> Repositório público: nunca versionar chave secreta (`service_role`), senha do banco ou tokens.

## 1. O projeto

A ZWAY é uma comunidade de jovens de Belo Horizonte (desenvolvimento pessoal, networking, conhecimento, empreendedorismo, esporte). Os 3 fundadores (Pedro, João e Cenoura) são os gestores da plataforma.

O front-end da **área de participantes** existe como protótipo em HTML, CSS e JavaScript puros (sem framework), para GitHub Pages. Hoje tudo é simulado em `localStorage`. O backend será **Supabase** (Postgres + Auth + RLS + Storage).

- **Repositório:** https://github.com/joaoslourenco/projeto-inicial-zway (branch `main`)
- **Dados simulados:** `area/data/mock.js`, um bloco por tabela futura.
- **Contrato de dados:** `area/services/api.js`. É a única porta de acesso das telas. Cada função exportada vira uma consulta, RPC ou função de banco; a implementação é trocada sem mexer nas telas.
- **Leia também:** o README (seção "Como os pontos funcionam").

## 2. Telas e o que cada uma consome

Login, Início, Calendário, Cultura, Campo do Conhecimento, Membros (lista e perfil), Ranking (abas Temporada e Geral), Pontos e Recompensas, Feedback, Configurações e o Painel de gestão (só gestores). Mobile é prioridade.

## 3. Entidades (colunas conforme o `mock.js`)

| Tabela | Campos principais |
|---|---|
| **membros** | `id`, `nome`, `email` (privado), `papel` (`membro`\|`gestor`), `foto`, `estuda_ou_faz`, `construindo_agora`, `interesses[]` (até 8), `link_social` (só http/https), `criado_em` |
| **temporadas** | `id`, `nome`, `inicio`, `fim` (trimestrais; a Temporada 1 é jan–mar/2027) |
| **premios_temporada** | `posicoes`, `premio` (texto) |
| **niveis** | `id`, `nome`, `minimo` (pontos totais), `beneficio`; editáveis pelo gestor |
| **conquistas** | `id`, `nome`, `regra` (só a definição; a obtenção é calculada) |
| **regras_pontos** | `tipo`, `rotulo`, `pontos`, `automatica`, `limite_semanal`, `como` |
| **eventos** | `id`, `titulo`, `descricao`, `tipo` (debate, livros, empreendedorismo, palestra, brainstorming, bemestar, esporte), `inicio`, `fim`, `local`, `pontos`, `vagas` (null = sem limite), `livro_id`, `criado_por` |
| **presencas** | `evento_id`, `membro_id`, `status` (`confirmado`\|`espera`\|`cancelado`), `checkin_em`, `criado_em` |
| **lancamentos** | `id`, `membro_id`, `pontos` (pode ser negativo), `tipo`, `origem` (`evento`\|`manual`\|`automatico`), `evento_id`, `presenca_id`, `estorno_de`, `referencia`, `amigo_id`, `descricao`, `criado_por`, `criado_em`, `ocorrido_em` |
| **livros** | `id`, `titulo`, `autor`, `cor`, `sinopse`, `livro_do_mes`, `mes` |
| **livros_membro** | `membro_id`, `livro_id`, `status` (`quero_ler`\|`lendo`\|`lido`), `conclusao` (null\|`pendente`\|`confirmada`), `atualizado_em` |
| **indicacoes** | `tipo` (livro, filme, documentario), `titulo`, `autor`, `motivo`, `membro_id`, `livro_id`, `status` (`pendente`\|`aprovada`\|`recusada`), `decidido_por`, `decidido_em` |
| **publicacoes** | `tipo` (video, artigo, noticia), `titulo`, `resumo`, `url`, `autor_id`, `criado_em` |
| **curtidas** | `publicacao_id`, `membro_id` (única por par) |
| **comentarios** | `publicacao_id`, `membro_id`, `texto` (até 500), `criado_em` |
| **feedbacks** | `evento_id`, `membro_id`, `nota` (1 a 5), `comentario`; um por membro e evento |
| **feedbacks_gerais** | `membro_id`, `texto` (até 1000) |
| **desafios** | `titulo`, `descricao`, `criterios[]` (até 8), `pontos`, `mes` (AAAA-MM, um por mês), `status` (`ativo`\|`encerrado`), `criado_por` |
| **progresso_desafios** | `desafio_id`, `membro_id`, `criterios_feitos[]`, `status` (`em_andamento`\|`aguardando`\|`confirmado`) |

## 4. Regras de negócio que o banco precisa garantir

**Pontos e lançamentos**
- O histórico só cresce. Corrigir é inserir um **estorno** (pontos negativos, `estorno_de` apontando para o original). Nunca há UPDATE nem DELETE em `lancamentos`.
- O estorno **herda o `ocorrido_em` do original**, para descontar na temporada certa.
- **Pontos totais** = soma de todos os lançamentos. Definem o **nível** (exibido nunca abaixo de 0).
- **Pontos da temporada** = soma dos lançamentos com `ocorrido_em` dentro da temporada. Definem o **ranking**.
- **Gestores não entram no ranking.** Empates dividem a mesma posição.
- **Pontos nunca são gastos.** Benefícios são desbloqueados por nível.

**Tipos de lançamento**
- `presenca`: gerado pelo check-in de um gestor, com os pontos do próprio evento. Desfazer o check-in gera estorno.
- `amigo`: exige `amigo_id`; só vale se o amigo já tem check-in; um amigo rende pontos **uma única vez** (`referencia = 'amigo:<id>'`, única para lançamentos positivos não estornados).
- `debate` e `outro`: manuais, por gestor.
- `livro_do_mes`: o membro marca como lido (`conclusao = pendente`) e o gestor confirma. Uma vez por livro.
- `indicar_livro`: só quando o gestor **aprova** a indicação.
- `desafio`: o gestor confirma quando todos os critérios estão marcados.
- `perfil_completo`: automático, uma vez (exige `estuda_ou_faz`, `construindo_agora`, ao menos 1 interesse e `link_social`).
- `feedback_evento`: automático, uma vez por evento, só depois do check-in.
- `comentario`: automático, com **teto semanal** (2 pts por comentário, até 10 pts por semana; semana começa na segunda-feira).

**Valores:** presença 20, amigo 30, debate 50, livro do mês 40, indicação 10, perfil 15, feedback 5, comentário 2, desafio = valor do desafio. Alterar uma regra vale só para lançamentos futuros.

**Níveis** (limites editáveis; o primeiro é sempre 0, ordem crescente): Novo 0, Em movimento 50, Ritmo 150, Constância 300, Referência 600.

**Conquistas** (calculadas, não gravadas): Primeiro passo (1º check-in), Ponte (3 amigos com check-in), Leitor (livro do mês concluído), Voz (conduziu debate), Constante (check-ins em 3 meses seguidos), Em campo (5 check-ins em eventos `esporte`), Curioso (comentou em 10 publicações diferentes), ~~Fundador da temporada~~ → **Embaixador Geração 1** (ver seção 8).

**Eventos:** com `vagas` e lotado, o membro entra na **lista de espera**; ao cancelar (ou aumentar o limite) o **primeiro da fila é promovido**. Presença com check-in não pode ser cancelada pelo membro. Quem chegou sem confirmar pode receber check-in direto.

**Outras:** um desafio por mês (e não se muda a quantidade de critérios com participantes); indicações de livro não são removíveis (histórico), filmes e documentários sim; só gestores publicam no Campo do Conhecimento; um livro do mês por vez.

## 5. Permissões (RLS)

- **Membro:** lê eventos, livros, publicações, ranking e diretório de membros (**sem e-mail**); lê só o **próprio** extrato; edita só o próprio perfil e conta; cria a própria presença, curtida, comentário, feedback, indicação (`pendente`) e progresso de desafio.
- **Gestor:** tudo do membro, mais: criar/editar eventos, check-in e desfazer, lançar/estornar pontos, editar regras e níveis, gerenciar desafios, aprovar indicações e conclusões, publicar/excluir publicações, definir o livro do mês, ver todos os feedbacks e indicadores, ver e-mails.
- Autenticação real (o login do protótipo aceita qualquer senha).

## 6. Funções que o front espera (viram RPC/consultas)

`getRanking(escopo)`, `getResumoPontos`, `getExtrato`, `getConquistas`, `getTemporada`, `lancarPontos`, `estornarLancamento`, `getEventos`, `salvarEvento`, `confirmarPresenca`, `cancelarPresenca`, `fazerCheckIn`, `desfazerCheckIn`, `getPresencas`, `getLivroDoMes`, `marcarLivro`, `indicarLivro`, `decidirIndicacao`, `confirmarConclusaoLivro`, `getPublicacoes`, `curtirPost`, `comentarPost`, `publicarPost`, `enviarFeedback`, `getDesafioAtual`, `marcarCriterio`, `confirmarDesafio`, `getIndicadores` — todas em `area/services/api.js`, com formatos de retorno e validações.

## 7. Indicadores do painel de gestão

Presença por evento (confirmados e check-ins); **taxa de retorno** (entre membros com ≥1 check-in, % com ≥2); novos membros nos últimos 30 dias; nota média dos feedbacks; pendências (indicações, conclusões de livro, desafios aguardando).

## 8. Decisões do projeto (resolvidas)

1. **Virada de temporada:** gestores criam a próxima temporada no painel. A função `encerrar_temporada` (só gestores) grava um retrato final do ranking em tabela de resultados (única exceção à regra "calcular em vez de gravar"). O selo "Top 10 da temporada" vem desse retrato. Entrega de prêmios é manual; o banco só registra que foi entregue.
2. **Benefícios por nível:** continuam texto nesta fase; não implementar regras (votação, inscrição antecipada, desconto), sem impedir isso depois.
3. **Fotos:** Supabase Storage, bucket `avatars`; cada membro envia só a própria; imagem até 1 MB; sem foto, avatar de iniciais.
4. **Embaixadores Geração 1:** tabela/campo próprio, nunca alterável pelo membro; limite de 50; vaga garantida ao se cadastrar durante a fase de embaixadores, por ordem de cadastro; mantém o título com ≥2 check-ins até 31/03/2027 (check-ins em eventos online contam se feitos por gestor). Substitui a conquista "Fundador da temporada" pelo selo **Embaixador Geração 1** ("fundador" fica reservado aos 3 sócios). Função pública (sem login) que retorna apenas vagas preenchidas e total, para o contador da landing, sem expor mais nada.
5. **Pagamentos e pré-venda:** fora do escopo; não amarrar o perfil a regra de plano.
6. **Importação inicial:** não migrar o `mock.js`; a primeira turma entra por **código de convite**; os 3 fundadores se cadastram normalmente e viram gestores por comando SQL documentado no seed.

## 9. Acréscimos em relação ao protótipo

- Cadastro **só com código de convite válido**: gestores geram códigos com limite de usos e podem desativá-los; o novo membro pode informar quem o convidou (alimenta o lançamento `amigo`).
- **Exclusão da própria conta (LGPD):** anonimizar o perfil e manter os lançamentos (para não quebrar ranking e histórico).
- **Campo do Conhecimento:** tipos `video`, `artigo`, `noticia` e **`audio`**; link externo (YouTube, Instagram, TikTok, site) ou arquivo no bucket `conteudo` (só gestores enviam; vídeo até 15 MB, áudio até 5 MB, imagem até 2 MB; leitura só para logados).
- Membro apaga o próprio comentário; gestor apaga qualquer um.
- Instruções de **backup manual semanal** (plano gratuito sem backup automático).

## 10. Segurança (obrigatório)

- RLS em **todas** as tabelas, com políticas explícitas por papel.
- Tudo que mexe em pontos, papéis, check-in, aprovações, temporadas ou embaixadores acontece por **funções no banco que validam quem chama**, nunca por lógica no navegador.
- Lançamentos automáticos (perfil, feedback, comentário com teto, amigo) em trigger/função, dentro de transação.
- Nenhum UPDATE/DELETE em `lancamentos`, garantido no banco.
- Um membro nunca pode: lançar pontos, fazer check-in, mudar o próprio papel, se marcar embaixador, aprovar a própria indicação ou confirmar o próprio livro.
- E-mail visível só para o próprio membro e para gestores.

## 11. Fora do escopo agora

Pagamentos, check-in por código (QR), PWA, publicações enviadas por membros, termos de uso e aceite. Não implementar, mas não dificultar.
