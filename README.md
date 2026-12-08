# ZWAY Group — projeto inicial

Comunidade de desenvolvimento pessoal e networking.

Site: https://zway-group.briskden8.chatgpt.site

Landing page e loja desenvolvidas em HTML, CSS e JavaScript. Produtos indisponíveis.

## Executar localmente

```sh
python -m http.server 4173
```

Abra http://localhost:4173. A loja fica em `loja.html`.

Os destinos de Instagram, inscrição e área dos participantes podem ser configurados em `config.js`.

As imagens são mockups de apresentação. Esta versão não processa cadastros ou pagamentos.

## HSTS (cabeçalho de segurança do `.htaccess`)

No lançamento o HSTS está com `max-age=86400` (1 dia), **sem** `includeSubDomains` e **sem** `preload`. Assim, se algo der errado com o certificado, o estrago dura no máximo um dia.
Quando e como aumentar (sempre editando a linha `Strict-Transport-Security` do `.htaccess` e publicando):
1. Depois de **1 semana** com `https://zway.com.br` e `https://www.zway.com.br` abrindo sem aviso de certificado e com a renovação automática do AutoSSL funcionando: `max-age=604800` (1 semana).
2. Depois de **1 mês** estável: `max-age=2592000` (30 dias).
3. Depois de **3 meses** estável: `max-age=31536000` (1 ano).
4. `includeSubDomains` só se TODOS os subdomínios existentes e futuros forem servidos por https. `preload` só com 1 ano de `max-age` e `includeSubDomains`, e lembrando que é praticamente irreversível: não use sem decisão consciente.
Cada degrau só sobe se o anterior não deu nenhum problema. Para recuar: `max-age=0` (e espere o prazo antigo expirar nos navegadores).

## Área dos participantes (protótipo)

**Página de lançamento:** `lancamento.html` (pré-cadastro, com contador de vagas e fechamento automático em 31/12/2026). Os botões "Fazer parte da comunidade" levam a ela (`joinUrl` em `config.js`). Para ver localmente, rode o servidor abaixo e abra http://localhost:4173/lancamento.html. As páginas `privacidade.html` e `regulamento.html` são **rascunhos** em revisão.

**Publicação, DNS e e-mail:** veja `docs/publicacao-e-email.md`. O endereço do site fica em `config.js` (`siteUrl`).

O botão "Sou participante" mostra **"em breve"** (`participantAreaEnabled: false` em `config.js`). Para desenvolvimento, ligue essa opção localmente e ele leva a `area/index.html`: um protótipo **sem backend**, com dados fictícios, para validar a experiência antes de construir a versão real. Qualquer senha serve. Na tela de login, "Entrar como Membro" usa a Marina e "Entrar como Gestor" usa o Pedro (os gestores são os três fundadores: Pedro, João e Cenoura).

### Telas

Login, Início, Calendário, Cultura, Campo do Conhecimento, Membros (lista e perfil), Ranking, Pontos e Recompensas, Feedback, Configurações e, só para gestores, o Painel de gestão (abas Eventos e presenças, Pontos, Cultura e Resumo).

### Como os pontos funcionam

- Todo ponto é um **lançamento** no histórico (`lancamentos`). Nada é sobrescrito: corrigir é lançar um **estorno** (pontos negativos), e o lançamento original continua visível.
- **Pontos totais** = soma de todos os lançamentos. Definem o **nível** (Novo, Em movimento, Ritmo, Constância, Referência). Pontos nunca são gastos.
- **Pontos da temporada** = lançamentos dentro da temporada atual. Definem o **ranking** (abas Temporada e Geral). Gestores não entram no ranking.
- **Conquistas** (selos) são calculadas a partir de presenças, lançamentos e comentários, nunca gravadas.
- Valores das regras, limites dos níveis, desafios do mês e eventos são editáveis no painel de gestão. Mudar uma regra vale só para lançamentos futuros.

### Arquitetura

- `area/data/mock.js`: único módulo com dados simulados (um bloco por entidade/tabela futura).
- `area/services/api.js`: única porta de acesso a dados (funções que retornam Promises). Também concentra validações e checagens de papel, que no backend real ficam no servidor. Para ligar o backend (provavelmente Supabase), troque só a implementação dessas funções.
- `area/js/screens/`: uma tela por arquivo (`gestao/` tem uma por aba). As telas nunca acessam `mock.js` nem `localStorage` diretamente.
- `area/js/ui.js`, `componentes.js`, `formularios.js`, `fluxo.js`: helpers de interface compartilhados.
- `area/area.css` (base) e `area/telas.css` (telas) reutilizam os tokens de `styles.css`.
- Rotas por hash (`#/ranking`), compatível com GitHub Pages.

As ações da demonstração ficam no `localStorage` do navegador. Para recomeçar, use "Restaurar demonstração" (login ou Configurações). Os módulos ES exigem servidor local, não abrem por `file://`.
