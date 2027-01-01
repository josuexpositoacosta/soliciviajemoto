// deno test --allow-env supabase/functions/enviar-aviso
import { generateKeyPairSync } from "node:crypto";
import { deepStrictEqual as igual } from "node:assert";
import { atender } from "./index.ts";

Deno.test("solo contesta a la base, manda solo el tipo y olvida los códigos caducados", async () => {
  // Una llave de usar y tirar, para firmar en la prueba.
  const { privateKey } = generateKeyPairSync("rsa", {
    modulusLength: 2048,
    publicKeyEncoding: { type: "spki", format: "pem" },
    privateKeyEncoding: { type: "pkcs8", format: "pem" },
  });
  Deno.env.set("FIREBASE_CUENTA_SERVICIO", JSON.stringify({ project_id: "p", client_email: "e", private_key: privateKey }));
  Deno.env.set("SUPABASE_URL", "https://base.test");
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "s");

  const salieron: { url: string; cuerpo: string }[] = [];
  globalThis.fetch = (url, opciones) => {
    const cuerpo = String(opciones?.body);
    salieron.push({ url: String(url), cuerpo });
    if (String(url).includes("oauth2")) return Promise.resolve(Response.json({ access_token: "t", expires_in: 3600 }));
    if (cuerpo.includes("viejo")) {
      return Promise.resolve(Response.json({ error: { details: [{ errorCode: "UNREGISTERED" }] } }, { status: 404 }));
    }
    if (cuerpo.includes("saturado")) return Promise.resolve(new Response("{}", { status: 503 }));
    return Promise.resolve(new Response("{}"));
  };
  const llamar = (clave?: string, aviso: object = { tipo: "precio" }) =>
    atender(
      new Request("https://f.test", {
        method: "POST",
        headers: clave === undefined ? {} : { "x-avisos-clave": clave },
        body: JSON.stringify({ ...aviso, segundos: 1800, codigos: ["bueno", "viejo", "saturado"] }),
      }),
    );

  // Sin clave puesta en la función tampoco entra nadie.
  igual((await llamar("")).status, 401);
  Deno.env.set("AVISOS_CLAVE", "la-buena");
  igual((await llamar()).status, 401);
  igual((await llamar("otra")).status, 401);
  igual(salieron.length, 0);

  igual((await llamar("la-buena")).status, 204);
  igual(JSON.parse(salieron[1].cuerpo), {
    message: {
      token: "bueno",
      data: { tipo: "precio" },
      android: { priority: "HIGH", ttl: "1800s", collapse_key: "precio" },
    },
  });
  igual(salieron.at(-1), {
    url: "https://base.test/rest/v1/rpc/olvidar_codigos_aviso",
    cuerpo: JSON.stringify({ p_codigos: ["viejo"] }),
  });

  // Los del pago: el día solo si viene, y el último sustituye al otro.
  const mandado = async (aviso: object) => {
    const antes = salieron.length;
    await llamar("la-buena", aviso);
    const { data, android } = JSON.parse(salieron[antes].cuerpo).message;
    return [data, android.collapse_key];
  };
  igual(await mandado({ tipo: "pago", hasta: "2027-02-04" }), [{ tipo: "pago", hasta: "2027-02-04" }, "pago"]);
  igual(await mandado({ tipo: "pago_mal" }), [{ tipo: "pago_mal" }, "pago"]);
  igual(await mandado({ tipo: "pago_parte" }), [{ tipo: "pago_parte" }, "pago"]);
  // No sustituye al de otro viaje que acaban de acordar.
  igual(await mandado({ tipo: "cancelado" }), [{ tipo: "cancelado" }, "cancelado"]);
  igual(salieron.filter((s) => s.url.includes("oauth2")).length, 1);
});
