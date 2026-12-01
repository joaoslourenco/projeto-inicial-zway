# ZWAY Group — projeto inicial

Comunidade de desenvolvimento pessoal e networking.

Site: https://zway-group.briskden8.chatgpt.site

Landing page e loja desenvolvidas em HTML, CSS e JavaScript. Produtos indisponíveis; pontos e recompensas planejados para uma próxima fase.

## Executar localmente

```sh
python -m http.server 4173
```

Abra http://localhost:4173. A loja fica em `loja.html`.

Os destinos de Instagram, inscrição e área dos participantes podem ser configurados em `config.js`.

As imagens são mockups de apresentação. Esta versão não processa cadastros ou pagamentos.

## Área dos participantes (protótipo)

O botão "Sou participante" leva a `area/index.html`: um protótipo **sem backend**, com dados fictícios, para validar a experiência antes de construir a versão real. Contas de exemplo: membro (Marina) e gestores (Pedro, João e Cenoura). Qualquer senha serve.

- `area/data/mock.js`: único módulo com dados simulados.
- `area/services/api.js`: única porta de acesso a dados (funções que retornam Promises). Para ligar um backend real, troque só a implementação dessas funções.
- `area/js/screens/`: uma tela por arquivo. As telas nunca acessam `mock.js` nem `localStorage` diretamente.

As ações da demonstração ficam no `localStorage` do navegador. Para recomeçar, use "Restaurar demonstração" na tela de login. Os módulos ES exigem servidor local (`python -m http.server 4173`), não abrem por `file://`.
