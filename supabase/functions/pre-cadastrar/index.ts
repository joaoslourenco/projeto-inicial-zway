// Public signup endpoint: saves through the existing database RPC, then notifies ZWAY via Resend.
const allowedOrigins = new Set(["https://zway.com.br", "https://www.zway.com.br"]);
const corsHeaders = {
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Vary": "Origin",
};

function json(body: unknown, status = 200, origin = "") {
  const headers = new Headers({ "Content-Type": "application/json; charset=utf-8", ...corsHeaders });
  if (origin && allowedOrigins.has(origin)) headers.set("Access-Control-Allow-Origin", origin);
  return new Response(status === 204 ? null : JSON.stringify(body), { status, headers });
}

function emailText(d: Record<string, unknown>) {
  const fields: Array<[string, unknown]> = [
    ["Nome", d.nome], ["E-mail", d.email], ["WhatsApp", d.whatsapp],
    ["Data de nascimento", d.data_nascimento], ["Plano de interesse", d.plano_interesse],
    ["Aceitou a política de privacidade", d.aceite_privacidade],
    ["Autorizou contato", d.aceite_contato], ["Código de indicação", d.ref_codigo],
    ["E-mail do responsável", d.responsavel_email],
    ["Responsável ciente", d.responsavel_ciente],
  ];
  return fields.map(([label, value]) => `${label}: ${value == null || value === "" ? "—" : String(value)}`).join("\n");
}

Deno.serve(async (req) => {
  const origin = req.headers.get("Origin") || "";
  if (req.method === "OPTIONS") return json({}, 204, origin);
  if (req.method !== "POST") return json({ message: "Método não permitido." }, 405, origin);
  if (!allowedOrigins.has(origin)) return json({ message: "Origem não permitida." }, 403);

  const contentLength = Number(req.headers.get("Content-Length") || 0);
  if (contentLength > 12_000) return json({ message: "Envio muito grande." }, 413, origin);

  let body: { p_dados?: Record<string, unknown> };
  try {
    body = await req.json();
  } catch {
    return json({ message: "Dados inválidos." }, 400, origin);
  }
  const dados = body?.p_dados;
  if (!dados || typeof dados !== "object" || Array.isArray(dados)) {
    return json({ message: "Dados inválidos." }, 400, origin);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const resendKey = Deno.env.get("RESEND_API_KEY");
  if (!supabaseUrl || !anonKey || !resendKey) {
    console.error("Missing required server configuration for signup notification.");
    return json({ message: "O serviço está temporariamente indisponível." }, 503, origin);
  }

  let dbResponse: Response;
  try {
    dbResponse = await fetch(`${supabaseUrl}/rest/v1/rpc/pre_cadastrar`, {
      method: "POST",
      headers: { "Content-Type": "application/json", apikey: anonKey, Authorization: `Bearer ${anonKey}` },
      body: JSON.stringify({ p_dados: dados }),
    });
  } catch {
    return json({ message: "Não foi possível enviar agora. Confira sua conexão e tente novamente." }, 502, origin);
  }
  const dbText = await dbResponse.text();
  if (!dbResponse.ok) {
    let error: Record<string, unknown> = {};
    try { error = JSON.parse(dbText); } catch { /* keep a safe generic message */ }
    return json({
      message: typeof error.message === "string" ? error.message : "Não foi possível concluir o pré-cadastro.",
      code: typeof error.code === "string" ? error.code : undefined,
    }, dbResponse.status, origin);
  }

  try {
    const emailResponse = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${resendKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        from: "ZWAY Pré-cadastro <nao-responda@zway.com.br>",
        to: ["contato@zway.com.br"],
        subject: "Novo pré-cadastro na ZWAY",
        text: emailText(dados),
      }),
    });
    if (!emailResponse.ok) {
      console.error("Resend notification failed with status", emailResponse.status);
      return json({ ok: true, emailSent: false }, 200, origin);
    }
  } catch {
    console.error("Resend notification request failed.");
    return json({ ok: true, emailSent: false }, 200, origin);
  }
  return json({ ok: true, emailSent: true }, 200, origin);
});
