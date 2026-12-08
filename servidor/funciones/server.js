// Orion Nova · servicio "funciones": reemplaza las Edge Functions de Supabase.
//   POST /functions/v1/cotizar          → solicitudes de cotización de la página principal
//   POST /functions/v1/recuperar-clave  → recuperar contraseña por correo (Brevo) y estado para administración
// Habla con la base a través de PostgREST con un token service_role que firma él mismo.
// Sin dependencias: solo Node 22.
//
// Variables (.env): JWT_SECRET, BREVO_API_KEY, CORREO_REMITENTE, CORREO_AVISOS (opcional)
"use strict";
const http = require("http");
const crypto = require("crypto");

const PGRST = process.env.PGRST_URL || "http://postgrest:3000";
const SECRET = process.env.JWT_SECRET || "";
const BREVO_KEY = process.env.BREVO_API_KEY || "";
const REMITENTE = process.env.CORREO_REMITENTE || "";
const AVISOS = process.env.CORREO_AVISOS || REMITENTE;
const BREVO_URL = process.env.BREVO_URL || "https://api.brevo.com/v3";
const PORT = Number(process.env.PORT || 8000);
if (SECRET.length < 32) { console.error("Falta JWT_SECRET (32+ caracteres)"); process.exit(1); }

/* ---------------- utilidades ---------------- */
const b64u = (b) => Buffer.from(b).toString("base64url");
function firmar(payload) {
  const h = b64u(JSON.stringify({ alg: "HS256", typ: "JWT" })), p = b64u(JSON.stringify(payload));
  return h + "." + p + "." + crypto.createHmac("sha256", SECRET).update(h + "." + p).digest("base64url");
}
function tokenServicio() {
  const now = Math.floor(Date.now() / 1000);
  return firmar({ role: "service_role", aud: "authenticated", iat: now, exp: now + 300 });
}
// Verifica un token de usuario (el mismo que firma la base al ingresar). Devuelve el payload o null.
function verificar(jwt) {
  const parts = String(jwt || "").split(".");
  if (parts.length !== 3) return null;
  const esperado = crypto.createHmac("sha256", SECRET).update(parts[0] + "." + parts[1]).digest();
  const dado = Buffer.from(parts[2], "base64url");
  if (dado.length !== esperado.length || !crypto.timingSafeEqual(dado, esperado)) return null;
  try {
    const c = JSON.parse(Buffer.from(parts[1], "base64url").toString("utf8"));
    if (!c.exp || c.exp < Date.now() / 1000 || c.role !== "authenticated" || !c.sub) return null;
    return c;
  } catch (e) { return null; }
}
const sha256 = (t) => crypto.createHash("sha256").update(t).digest("hex");
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const clean = (v, max) => String(v ?? "").replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F]/g, "").trim().slice(0, max);

// Llamada a PostgREST como service_role
async function db(method, path, body, profile) {
  const h = { Authorization: "Bearer " + tokenServicio(), "Content-Type": "application/json", Accept: "application/json" };
  if (profile) h["Content-Profile"] = h["Accept-Profile"] = profile;
  if (method === "POST" && !path.startsWith("/rpc/")) h.Prefer = "return=representation";
  const r = await fetch(PGRST + path, { method, headers: h, body: body === undefined ? undefined : JSON.stringify(body) });
  const txt = await r.text();
  let data = null; try { data = txt ? JSON.parse(txt) : null; } catch (e) { data = txt; }
  return r.ok ? { data, error: null } : { data: null, error: (data && data.message) || ("HTTP " + r.status) };
}
const rpc = (fn, args, profile) => db("POST", "/rpc/" + fn, args || {}, profile);

async function brevo(to, toName, subject, html, text, replyTo) {
  if (!BREVO_KEY || !REMITENTE) return false;
  try {
    const r = await fetch(BREVO_URL + "/smtp/email", {
      method: "POST",
      headers: { "api-key": BREVO_KEY, "Content-Type": "application/json", accept: "application/json" },
      body: JSON.stringify({
        sender: { name: "Orion Nova Technologies", email: REMITENTE },
        to: [{ email: to, name: toName || to }],
        ...(replyTo ? { replyTo } : {}),
        subject, htmlContent: html, textContent: text,
      }),
    });
    if (!r.ok) console.error("brevo", r.status, await r.text().catch(() => ""));
    return r.ok;
  } catch (e) { console.error("brevo", String(e)); return false; }
}

/* ---------------- cotizar ---------------- */
const SERVICIOS = {
  "ia-automatizacion": "Inteligencia artificial y automatización",
  "web-movil": "Desarrollo web y aplicaciones móviles",
  "software-medida": "Software a la medida",
  "ciberseguridad": "Ciberseguridad",
  "nube-redes": "Nube, servidores y bases de datos",
  "iot-datos": "IoT y analítica de datos",
  "marketing": "Marketing digital",
  "nova-restaurantes": "Unir mi restaurante u hotel a NOVA",
  "otro": "Otro",
};
const PRESUPUESTO = {
  "menos-2m": "Menos de $2.000.000", "2m-5m": "$2.000.000 a $5.000.000", "5m-15m": "$5.000.000 a $15.000.000",
  "mas-15m": "Más de $15.000.000", "por-definir": "Por definir",
};
const PLAZO = { "menos-1-mes": "Menos de 1 mes", "1-3-meses": "1 a 3 meses", "3-6-meses": "3 a 6 meses", "flexible": "Flexible" };

async function cotizar(b, ip) {
  if (clean(b.sitio_web, 200)) return [200, { ok: true, msg: "Recibido." }]; // campo trampa para robots
  const d = {
    nombre: clean(b.nombre, 80),
    correo: clean(b.correo, 120).toLowerCase(),
    celular: clean(b.celular, 20).replace(/[\s()+-]/g, "").replace(/^57(?=3\d{9}$)/, "") || null,
    empresa: clean(b.empresa, 100) || null,
    servicio: clean(b.servicio, 40),
    descripcion: clean(b.descripcion, 2000),
    presupuesto: clean(b.presupuesto, 20) || null,
    plazo: clean(b.plazo, 20) || null,
    acepta_datos: b.acepta_datos === true,
  };
  const errs = {};
  if (d.nombre.length < 2) errs.nombre = "Escribe tu nombre.";
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(d.correo)) errs.correo = "Revisa tu correo: debe verse como nombre@empresa.com.";
  if (d.celular && !/^3\d{9}$/.test(d.celular)) errs.celular = "El celular debe tener 10 dígitos y empezar por 3.";
  if (!SERVICIOS[d.servicio]) errs.servicio = "Elige el servicio que te interesa.";
  if (d.descripcion.length < 10) errs.descripcion = "Cuéntanos un poco más de tu proyecto (mínimo 10 caracteres).";
  if (d.presupuesto && !PRESUPUESTO[d.presupuesto]) errs.presupuesto = "Elige una opción de presupuesto.";
  if (d.plazo && !PLAZO[d.plazo]) errs.plazo = "Elige una opción de plazo.";
  if (!d.acepta_datos) errs.acepta_datos = "Necesitamos tu autorización para tratar tus datos.";
  if (Object.keys(errs).length) return [400, { ok: false, msg: "Revisa los campos marcados.", errores: errs }];

  const g = await rpc("cotizacion_guard", { p_ip_hash: sha256("orion:" + ip), p_correo: d.correo });
  if (g.data !== true) return [429, { ok: false, msg: "Recibimos varias solicitudes seguidas. Espera una hora o escríbenos por WhatsApp al 300 444 0009." }];

  const ins = await db("POST", "/cotizaciones?select=id,created_at", d);
  const row = Array.isArray(ins.data) ? ins.data[0] : null;
  if (ins.error || !row) {
    console.error("insert", ins.error);
    return [500, { ok: false, msg: "No pudimos guardar tu solicitud. Intenta de nuevo o escríbenos por WhatsApp al 300 444 0009." }];
  }

  const folio = "ON-" + String(row.id).padStart(5, "0");
  const filas = [
    ["Folio", folio], ["Nombre", d.nombre], ["Correo", d.correo], ["Celular", d.celular || "—"], ["Empresa", d.empresa || "—"],
    ["Servicio", SERVICIOS[d.servicio]], ["Presupuesto", d.presupuesto ? PRESUPUESTO[d.presupuesto] : "—"],
    ["Plazo", d.plazo ? PLAZO[d.plazo] : "—"], ["Proyecto", d.descripcion],
  ];
  const tabla = filas.map(([k, v]) => `<tr><td style="padding:6px 12px 6px 0;color:#94a3b8;vertical-align:top">${k}</td><td style="padding:6px 0;color:#fff;white-space:pre-wrap">${esc(v)}</td></tr>`).join("");
  const shell = (title, body) => `<div style="font-family:Arial,Helvetica,sans-serif;background:#08111F;padding:28px;color:#e2e8f0"><div style="max-width:560px;margin:0 auto;background:#101B32;border:1px solid #1e2b47;border-radius:14px;padding:28px"><p style="margin:0 0 6px;letter-spacing:.2em;font-size:12px;color:#06B6D4">ORION NOVA TECHNOLOGIES</p><h1 style="margin:0 0 16px;font-size:22px;color:#fff">${title}</h1>${body}</div></div>`;
  const [aviso, confirmacion] = await Promise.all([
    AVISOS ? brevo(AVISOS, "Orion Nova", `Nueva cotización ${folio}: ${SERVICIOS[d.servicio]}`,
      shell("Nueva solicitud de cotización", `<table style="font-size:14px;border-collapse:collapse">${tabla}</table><p style="margin:18px 0 0;font-size:13px;color:#94a3b8">También la ves en tu panel: Mi cuenta → Solicitudes.</p>`),
      filas.map(([k, v]) => `${k}: ${v}`).join("\n"), { email: d.correo, name: d.nombre }) : Promise.resolve(false),
    brevo(d.correo, d.nombre, `Recibimos tu solicitud (${folio})`,
      shell("Recibimos tu solicitud", `<p style="color:#cbd5e1;margin:0 0 14px">Hola ${esc(d.nombre.split(" ")[0])}, gracias por escribirnos. Tu solicitud de <b style="color:#fff">${esc(SERVICIOS[d.servicio])}</b> quedó registrada con el folio <b style="color:#67E8F9">${folio}</b>.</p><p style="color:#cbd5e1;margin:0 0 14px">Revisaremos lo que nos contaste y te contactaremos para conversar sobre tu proyecto y preparar la propuesta.</p><p style="color:#94a3b8;font-size:13px;margin:0">Si necesitas agregar algo, responde este correo o escríbenos por WhatsApp al +57 300 444 0009.</p>`),
      `Hola ${d.nombre}, recibimos tu solicitud (${folio}) de ${SERVICIOS[d.servicio]}. Te contactaremos pronto. WhatsApp: +57 300 444 0009.`),
  ]);
  return [200, { ok: true, folio, confirmacion, aviso, msg: `Solicitud recibida. Tu folio es ${folio}.` }];
}

/* ---------------- recuperar-clave ---------------- */
const USER_RE = /^[a-z0-9_.]{3,20}$/;
const GENERIC = "Si el usuario existe y tiene correo registrado, te enviamos un código. Revisa tu bandeja de entrada y la carpeta de spam.";
function pwPolicy(p, user) {
  const cls = (/[a-z]/.test(p) ? 1 : 0) + (/[A-Z]/.test(p) ? 1 : 0) + (/\d/.test(p) ? 1 : 0) + (/[^A-Za-z0-9]/.test(p) ? 1 : 0);
  if (p.toLowerCase().includes(user.toLowerCase())) return "La contraseña no puede contener tu usuario.";
  if (p.length < 10) return "La contraseña necesita al menos 10 caracteres.";
  if (p.length > 72) return "La contraseña es demasiado larga (máximo 72 caracteres).";
  if (cls < 3) return "Combina al menos tres tipos: minúscula, mayúscula, número y símbolo.";
  return null;
}
// El código nunca se guarda en claro: solo su huella, mezclada con el secreto del servidor
const codeHash = (uid, code) => sha256("orion-reset:" + uid + ":" + code + ":" + SECRET);

function correoCodigo(name, code) {
  const first = esc((name || "").split(" ")[0] || "");
  const html = `<div style="font-family:Arial,Helvetica,sans-serif;background:#05070f;padding:28px;color:#e9edf8">
  <div style="max-width:480px;margin:0 auto;background:#0e1530;border:1px solid #1f2a52;border-radius:14px;padding:28px">
    <p style="margin:0 0 6px;letter-spacing:.2em;font-size:12px;color:#53c6ff">ORION NOVA TECHNOLOGIES</p>
    <h1 style="margin:0 0 16px;font-size:22px">Recupera tu contraseña</h1>
    <p style="margin:0 0 16px;color:#cdd4e6">Hola${first ? " " + first : ""}, este es tu código para crear una contraseña nueva:</p>
    <p style="margin:0 0 16px;font-size:34px;font-weight:bold;letter-spacing:.3em;color:#ffffff">${code}</p>
    <p style="margin:0 0 8px;color:#cdd4e6">Vence en 10 minutos. Escríbelo en la página donde lo pediste.</p>
    <p style="margin:16px 0 0;font-size:13px;color:#97a3c7">ORI te recuerda: nadie de Orion Nova te pedirá este código. Si tú no lo pediste, ignora este correo y tu contraseña seguirá igual.</p>
  </div></div>`;
  const text = `Orion Nova Technologies\n\nTu código para recuperar la contraseña es ${code}. Vence en 10 minutos.\n\nNadie de Orion Nova te pedirá este código. Si no lo pediste, ignora este correo.`;
  return { html, text };
}

async function recuperar(body, ip, authHeader) {
  const accion = String(body.accion || "");
  const configured = !!BREVO_KEY && !!REMITENTE;

  if (accion === "estado") {
    const who = verificar(String(authHeader || "").replace(/^Bearer\s+/i, ""));
    if (!who) return [401, { ok: false, msg: "Inicia sesión como administrador." }];
    const adm = await db("GET", "/admins?select=uid&uid=eq." + encodeURIComponent(who.sub));
    if (!Array.isArray(adm.data) || !adm.data.length) return [403, { ok: false, msg: "Solo administración puede ver este estado." }];
    let cuenta = null, err = null, remitenteOk = null;
    if (configured) {
      try {
        const h = { "api-key": BREVO_KEY, accept: "application/json" };
        const r = await fetch(BREVO_URL + "/account", { headers: h });
        const j = await r.json().catch(() => ({}));
        if (r.ok) {
          const p = Array.isArray(j.plan) ? j.plan[0] : null;
          cuenta = { plan: String((p && p.type) || "free"), creditos: p && typeof p.credits === "number" ? p.credits : null };
          const s = await fetch(BREVO_URL + "/senders", { headers: h });
          const sj = await s.json().catch(() => ({}));
          if (s.ok && Array.isArray(sj.senders)) {
            const f = sj.senders.find((x) => String(x.email || "").toLowerCase() === REMITENTE.toLowerCase());
            remitenteOk = !!(f && f.active);
          }
        } else err = r.status === 401 ? "clave" : "brevo";
      } catch (e) { err = "red"; }
    }
    const st = await rpc("recovery_stats");
    return [200, { ok: true, env: { key: !!BREVO_KEY, from: !!REMITENTE, remitente: REMITENTE }, cuenta, remitenteOk, err, stats: st.data || {} }];
  }

  if (!configured) return [503, { ok: false, msg: "La recuperación por correo todavía no está activada. Escríbenos al WhatsApp 300 444 0009." }];
  const usuario = String(body.usuario || "").trim().toLowerCase();
  if (!USER_RE.test(usuario)) return [400, { ok: false, msg: "Escribe un usuario válido." }];

  const ipHash = sha256("orion:" + ip);
  const guard = async (kind) => (await rpc("recovery_guard", { p_username: usuario, p_ip_hash: ipHash, p_kind: kind })).data === true;
  const lk = await rpc("recovery_lookup", { p_username: usuario });
  const acct = Array.isArray(lk.data) && lk.data[0] ? lk.data[0] : null;
  const email = acct && acct.email && /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(acct.email) ? acct.email : null;

  if (accion === "enviar") {
    if (!(await guard("enviar"))) return [429, { ok: false, msg: "Demasiadas solicitudes. Espera una hora antes de pedir otro código." }];
    if (!acct || !email) return [200, { ok: true, msg: GENERIC }];
    const code = String(crypto.randomInt(0, 1000000)).padStart(6, "0");
    await rpc("recovery_code_set", { p_uid: acct.uid, p_hash: codeHash(acct.uid, code) });
    const m = correoCodigo(acct.name || "", code);
    await brevo(email, acct.name || "", "Tu código para recuperar la contraseña: " + code, m.html, m.text);
    return [200, { ok: true, msg: GENERIC }];
  }

  if (accion === "confirmar") {
    const codigo = String(body.codigo || "").replace(/\D/g, "");
    const clave = String(body.clave || "");
    if (codigo.length !== 6) return [400, { ok: false, msg: "Escribe el código de 6 dígitos que te llegó al correo." }];
    const bad = pwPolicy(clave, usuario);
    if (bad) return [400, { ok: false, msg: bad }];
    if (!(await guard("confirmar"))) return [429, { ok: false, msg: "Demasiados intentos. Espera una hora y pide un código nuevo." }];
    const wrong = { ok: false, msg: "El código no es correcto o ya venció. Pide uno nuevo." };
    if (!acct) return [400, wrong];
    const res = (await rpc("recovery_code_check", { p_uid: acct.uid, p_hash: codeHash(acct.uid, codigo) })).data;
    if (res === "bloqueado") return [400, { ok: false, msg: "Fallaste el código demasiadas veces. Pide uno nuevo." }];
    if (res !== "ok") return [400, wrong];
    const up = await rpc("admin_set_password", { p_uid: acct.uid, p_password: clave }, "auth_api");
    if (up.error || up.data !== true) {
      console.error("admin_set_password", up.error);
      return [400, { ok: false, msg: "No se pudo cambiar la contraseña. Intenta de nuevo." }];
    }
    await guard("exito");
    try {
      const path = "audit/" + acct.uid;
      const cur = await db("GET", "/docs?select=data&path=eq." + encodeURIComponent(path));
      const prev = Array.isArray(cur.data) && cur.data[0] && cur.data[0].data;
      const ev = prev && Array.isArray(prev.events) ? prev.events.slice(-39) : [];
      ev.push({ t: Date.now(), e: "recuperacion-completada", d: "correo" });
      await rpc("doc_set", { p_path: path, p_data: { events: ev.slice(-40) } });
    } catch (e) { /* mejor esfuerzo */ }
    return [200, { ok: true, msg: "Contraseña actualizada. Ya puedes ingresar con tu nueva contraseña." }];
  }
  return [400, { ok: false, msg: "Acción no válida." }];
}

/* ---------------- servidor HTTP ---------------- */
const RUTAS = { "/functions/v1/cotizar": cotizar, "/functions/v1/recuperar-clave": recuperar };

const server = http.createServer((req, res) => {
  const send = (status, body) => {
    res.writeHead(status, { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" });
    res.end(JSON.stringify(body));
  };
  const url = (req.url || "").split("?")[0];
  if (url === "/salud") return send(200, { ok: true });
  const fn = RUTAS[url];
  if (!fn) return send(404, { ok: false, msg: "No encontrado." });
  if (req.method !== "POST") return send(405, { ok: false, msg: "Método no permitido." });
  let raw = "", size = 0;
  req.on("data", (c) => { size += c.length; if (size > 64 * 1024) { req.destroy(); } else raw += c; });
  req.on("end", async () => {
    let body;
    try { body = JSON.parse(raw || "null"); } catch (e) { body = null; }
    if (!body || typeof body !== "object") return send(400, { ok: false, msg: "Solicitud inválida." });
    const ip = String(req.headers["x-real-ip"] || "").trim() || "sin-ip";
    try {
      const [status, out] = await fn(body, ip, req.headers.authorization);
      send(status, out);
    } catch (e) {
      console.error(url, e);
      send(500, { ok: false, msg: "Error del servidor. Intenta de nuevo." });
    }
  });
});
server.listen(PORT, () => console.log("funciones Orion Nova escuchando en el puerto " + PORT));
