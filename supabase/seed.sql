-- =====================================================================================
-- seed.sql · dados iniciais e comandos de configuração
-- Cresce a cada fase (fase 3 acrescenta regras de pontos, níveis, conquistas e a Temporada 1).
-- NÃO é uma migration: leia, ajuste e rode as partes que fizerem sentido, uma de cada vez, no SQL Editor.
--
-- ⚠ REPOSITÓRIO PÚBLICO: nunca grave aqui e-mails reais, códigos de convite reais, senhas ou chaves.
--    Os valores abaixo são exemplos. Os códigos reais você copia da tela e usa na hora.
-- =====================================================================================


-- ===================================================================== FASE 1 · primeiros acessos

-- (1) Código de convite dos FUNDADORES (3 usos). Rode, COPIE o código que aparecer e use no cadastro dos 3.
--     Não salve o código em nenhum arquivo do projeto.
insert into public.convites (codigo, descricao, limite_usos)
values (interno.gerar_codigo(), 'Fundadores', 3)
returning codigo, limite_usos;

-- (2) Depois que os 3 fundadores se cadastrarem E confirmarem o e-mail, promova cada um a gestor.
--     Troque pelo e-mail real de cada um (um comando por pessoa) e rode no SQL Editor:
--
--   select interno.promover_a_gestor('fundador1@exemplo.com');   -- Pedro
--   select interno.promover_a_gestor('fundador2@exemplo.com');   -- João
--   select interno.promover_a_gestor('fundador3@exemplo.com');   -- Cenoura
--
--     Esse comando só funciona no SQL Editor (o navegador não tem permissão para executá-lo).
--     Se a pessoa estiver ocupando uma vaga de embaixador, a vaga é liberada automaticamente.

-- (3) Quando a plataforma abrir, defina o INÍCIO da fase de cadastro dos embaixadores (fim: 28/02/2027).
--     Troque a data/hora de início. Até lá, ninguém ocupa vaga de embaixador.
--
--   update public.config_embaixadores
--      set cadastro_inicio = timestamptz '2026-12-15 09:00:00-03', atualizado_em = now();
--
--     (Depois da primeira conta de gestor existir, o painel faz isso pela função salvar_config_embaixadores.)

-- (4) Conferir quem são os gestores e quantas vagas de embaixador estão ocupadas:
--
--   select m.nome, p.email from public.membros m join public.membros_privado p on p.membro_id = m.id where m.papel = 'gestor';
--   select public.contador_embaixadores();


-- ===================================================================== FASE 3 (será acrescentada)
-- regras_pontos, niveis, conquistas e Temporada 1.
