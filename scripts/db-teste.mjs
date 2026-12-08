// Ferramenta LOCAL para o ambiente de TESTE (zway-teste). Nunca fala com o projeto real.
//   node scripts/db-teste.mjs aplicar supabase/migrations/0321_*.sql   -> roda a(s) migration(s) no zway-teste
//   node scripts/db-teste.mjs rodar supabase/tests/seguranca.sql        -> roda um script e mostra o resultado/relatorio
//   node scripts/db-teste.mjs aplicar-pendentes                         -> aplica as migrations ainda nao registradas (ordem numerica)
// A conexao vem de .env (ZWAY_TESTE_DB_URL), que e ignorado pelo git. Veja scripts/env.exemplo.
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
const require = createRequire(import.meta.url);
const { Client } = require('pg');

const REF_TESTE = 'wgvtnrbacczdpbptdtai';
const REF_REAL = 'ldjobmqbfwctgnqarsjt';
const raiz = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

function lerEnv() {
  const f = path.join(raiz, '.env');
  if (!fs.existsSync(f)) { console.error('Falta o arquivo .env na raiz (veja scripts/env.exemplo).'); process.exit(2); }
  for (const l of fs.readFileSync(f, 'utf8').split(/\r?\n/)) {
    const m = l.match(/^\s*([A-Z0-9_]+)\s*=\s*(.*?)\s*$/);
    if (m) process.env[m[1]] ??= m[2].replace(/^["']|["']$/g, '');
  }
}
lerEnv();
const url = process.env.ZWAY_TESTE_DB_URL;
if (!url) { console.error('ZWAY_TESTE_DB_URL ausente no .env.'); process.exit(2); }
if (url.includes(REF_REAL) || !url.includes(REF_TESTE)) {
  console.error('RECUSADO: a URL nao e do zway-teste (' + REF_TESTE + '). Esta ferramenta nunca toca o projeto real.');
  process.exit(3);
}

const [cmd, ...args] = process.argv.slice(2);
const c = new Client({ connectionString: url, ssl: { rejectUnauthorized: false } });
await c.connect();
try {
  const chk = await c.query("select current_database() db, current_setting('server_version') v");
  console.log('conectado ao zway-teste (' + chk.rows[0].db + ', pg ' + chk.rows[0].v + ')');
  if (cmd === 'aplicar' || cmd === 'rodar') {
    for (const f of args) {
      const sql = fs.readFileSync(f, 'utf8');
      try {
        const r = await c.query(sql);
        console.log('OK  ' + path.basename(f));
        for (const x of [].concat(r)) if (x && x.rows && x.rows.length && x.fields.length >= 1) {
          for (const l of x.rows) console.log('  ' + Object.values(l).map(v => String(v)).join(' | '));
        }
      }
      catch (e) {
        if (cmd === 'rodar' && /RESULTADO/.test(e.message)) console.log(e.message);   // os testes terminam com um RAISE de proposito (desfaz tudo)
        else { console.error('ERRO ' + path.basename(f) + ': ' + e.message); try { await c.query('rollback'); } catch {} process.exitCode = 1; break; }
      }
    }
  } else {
    console.error('Uso: aplicar <arquivos...> | rodar <arquivos...>'); process.exitCode = 2;
  }
} finally { await c.end(); }
