# Como aplicar uma migration no projeto REAL (pelo SQL Editor)

Depois que os dados reais entram, o conector do projeto real fica **somente leitura**. Toda migration nova vai assim:
quem prepara (Claude) entrega o arquivo já testado; **você** aplica; Claude só **confere em modo leitura**.

## Antes (Claude faz, no zway-teste)
1. A migration passa no `supabase/tests/seguranca.sql` completo (zway-teste) e em `supabase/verificacao/acesso.sql`.
2. Claude entrega: o caminho do arquivo `supabase/migrations/NNNN_nome.sql` e o que ele altera, em linguagem simples.

## Aplicar (você)
1. Abra o Supabase > projeto **zway** (o REAL, não o zway-teste) > **SQL Editor** > **New query**.
2. Confira o nome do projeto no canto superior esquerdo. Se disser "zway-teste", PARE.
3. Abra o arquivo da migration no editor de texto, **copie tudo** e cole no SQL Editor.
4. Leia o início do arquivo: ele diz o que muda e se é seguro reaplicar. Se aparecer `drop table`, `truncate` ou `delete`
   sem `where` e ninguém avisou, PARE e pergunte.
5. Clique em **Run**. Resultado esperado: "Success. No rows returned". Se aparecer erro, **não rode de novo**: copie a
   mensagem e mande para o Claude (a maioria das migrations roda dentro de `begin; ... commit;`, então o erro desfaz tudo).
6. Avise o Claude: "apliquei a NNNN".

## Depois (Claude, só leitura)
- Roda no real as consultas de `supabase/verificacao/acesso.sql` (ou as da migration) e o advisor de segurança.
- Confere que nenhuma tabela ficou sem RLS, que o visitante só executa as funções públicas esperadas e que a contagem de
  funções/travas bate.
- O `seguranca.sql` **não roda no real** (ele exige banco vazio e apaga o que criou). Só no zway-teste.

## Regras que não mudam
- Migration nova = arquivo novo com o próximo número. Nunca editar uma migration que já foi aplicada no real.
- Todo `UPDATE` em migration tem `WHERE` explícito.
- Antes de qualquer migration que mexa em dados existentes, faça um backup (Supabase > Database > Backups) e anote o horário.
- Nada de chaves secretas ou senhas no repositório (ele é público).
