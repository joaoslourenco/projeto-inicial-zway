# ⚠ RASCUNHO — Aceite do responsável (menores de 18 anos)

> **Texto provisório, sem validação jurídica.** Serve apenas para testar o fluxo de cadastro. Antes de abrir a
> plataforma ao público, ele deve ser revisado por quem entende de LGPD e de direitos de crianças e adolescentes,
> e a versão final substitui esta. O banco registra qual versão foi aceita (`responsavel_aceite_versao`, hoje `rascunho-v0`);
> ao publicar o texto final, mude o valor da chave `versao_aceite_responsavel` em `config_plataforma`.

## Onde aparece
No cadastro, quando a data de nascimento indicar menos de 18 anos. A pessoa informa o **e-mail de um responsável** e
marca a caixa de aceite abaixo. Sem os dois, o cadastro não é concluído.

## Texto da caixa de aceite (rascunho)

> Declaro que o(a) responsável legal pelo(a) menor que está se cadastrando na comunidade ZWAY, cujo e-mail informei acima,
> **está ciente** da participação dele(a) na plataforma e nos encontros da comunidade.

## O que o banco guarda
- E-mail do responsável e data/hora do aceite, junto com a versão do texto aceito.
- Esses dados ficam em `membros_privado`: só o próprio membro e os gestores podem ler.
- A idade e a data de nascimento **nunca** aparecem no perfil público.

## Pontos para a revisão jurídica
- O aceite hoje é uma declaração do próprio menor; não há verificação de que o e-mail informado pertence mesmo a um responsável.
- Avaliar se é necessário enviar um e-mail de ciência/consentimento ao responsável (com confirmação).
- Idade mínima configurada: 14 anos (`idade_minima` em `config_plataforma`, provisória).
- Definir prazo de retenção e fluxo de exclusão a pedido do responsável.
- Eventos presenciais com menores: regras de autorização e responsabilidade.
