// Pasa a Firebase los avisos con la app cerrada (docs/03-datos.md). Solo la llama la base de datos, desde privado.avisar_telefono(), con la
// clave AVISOS_CLAVE. A Google solo le llega de qué tipo es el aviso y, si se confirmó un pago, hasta qué día: el texto lo pone la app.
//
// Secretos de la función, nunca en el repositorio: AVISOS_CLAVE y FIREBASE_CUENTA_SERVICIO (el JSON entero de la cuenta de servicio).
import { Buffer } from "node:buffer";
import { createHash, createSign, timingSafeEqual } from "node:crypto";

type Aviso = { tipo: string; hasta?: string; segundos: number; codigos: string[] };

const resumen = (texto: string) => createHash("sha256").update(texto).digest();

// La llave de Google dura una hora: se reutiliza mientras la función siga en memoria.
let llave = { texto: "", hasta: 0 };

async function llaveDeGoogle(cuenta: { client_email: string; private_key: string }): Promise<string> {
  const ahora = Math.floor(Date.now() / 1000);
  if (llave.hasta > ahora) return llave.texto;
  const parte = (dato: unknown) => Buffer.from(JSON.stringify(dato)).toString("base64url");
  const peticion = parte({ alg: "RS256", typ: "JWT" }) + "." + parte({
    iss: cuenta.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: ahora,
    exp: ahora + 3600,
  });
  const firma = createSign("RSA-SHA256").update(peticion).sign(cuenta.private_key).toString("base64url");
  const r = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${peticion}.${firma}`,
    }),
  });
  if (!r.ok) throw new Error(`Google no dio la llave: ${r.status}`);
  const dada = await r.json();
  llave = { texto: dada.access_token, hasta: ahora + dada.expires_in - 60 };
  return llave.texto;
}

/** false si Firebase dice que ese código ya no vale. */
async function mandar(url: string, autorizacion: string, aviso: Aviso, codigo: string): Promise<boolean> {
  const r = await fetch(url, {
    method: "POST",
    headers: { Authorization: `Bearer ${autorizacion}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      message: {
        token: codigo,
        data: { tipo: aviso.tipo, hasta: aviso.hasta },
        // Con el mismo collapse_key, al volver internet solo llega el último. «pago» y «pago_mal» lo comparten.
        android: { priority: "HIGH", ttl: `${aviso.segundos}s`, collapse_key: aviso.tipo.split("_")[0] },
      },
    }),
  });
  if (r.ok) return true;
  const fallo = await r.text();
  if (r.status === 404 && fallo.includes("UNREGISTERED")) return false;
  console.error(`Firebase no aceptó el aviso: ${r.status}`);
  return true;
}

export async function atender(peticion: Request): Promise<Response> {
  const clave = Deno.env.get("AVISOS_CLAVE");
  const dada = peticion.headers.get("x-avisos-clave") ?? "";
  if (!clave || !timingSafeEqual(resumen(clave), resumen(dada))) return new Response(null, { status: 401 });

  const aviso: Aviso = await peticion.json();
  const cuenta = JSON.parse(Deno.env.get("FIREBASE_CUENTA_SERVICIO")!);
  const autorizacion = await llaveDeGoogle(cuenta);
  const url = `https://fcm.googleapis.com/v1/projects/${cuenta.project_id}/messages:send`;
  const valen = await Promise.all(aviso.codigos.map((c) => mandar(url, autorizacion, aviso, c)));

  const caducados = aviso.codigos.filter((_, i) => !valen[i]);
  if (caducados.length > 0) {
    const servicio = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const r = await fetch(`${Deno.env.get("SUPABASE_URL")}/rest/v1/rpc/olvidar_codigos_aviso`, {
      method: "POST",
      headers: { apikey: servicio, Authorization: `Bearer ${servicio}`, "Content-Type": "application/json" },
      body: JSON.stringify({ p_codigos: caducados }),
    });
    if (!r.ok) console.error(`No se borraron los códigos caducados: ${r.status}`);
  }
  return new Response(null, { status: 204 });
}

if (import.meta.main) Deno.serve(atender);
