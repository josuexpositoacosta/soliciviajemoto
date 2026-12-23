// Compila la demostración (test/web/demo.dart), la abre en un Chromium sin ventana, recorre las pantallas
// tocando y guarda capturas con tres tamaños de letra y los dos temas. Solo usa Node (>= 22) y Chromium.
// Cómo se usa: docs/10-comprobar-sin-telefono.md
import { spawn, spawnSync } from 'node:child_process';
import { createReadStream, existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { extname, join, normalize, resolve } from 'node:path';
import { setTimeout as dormir } from 'node:timers/promises';
import { parseArgs } from 'node:util';

const { values: op } = parseArgs({
  options: {
    salida: { type: 'string', default: 'build/comprobar-web' },
    solo: { type: 'string' }, // recorridos separados por comas
    letra: { type: 'string', default: '100,140,200' },
    tema: { type: 'string', default: 'claro,oscuro' },
    'sin-compilar': { type: 'boolean', default: false },
    servir: { type: 'boolean', default: false },
    puerto: { type: 'string', default: '0' },
    chromium: { type: 'string', default: process.env.CHROMIUM ?? 'chromium' },
  },
});

const RAIZ = resolve(import.meta.dirname, '..');
const WEB = join(RAIZ, 'build/web-demo');
const SALIDA = resolve(op.salida);
const ANCHO = 360;
const ALTO = 760;

// ---------- Recorridos: qué se toca en cada escenario. `p` es la Pagina de abajo. ----------

const alUbicacion = async (p) => {
  await p.ver(/Estás en Santa Clara/);
  await p.foto('ubicacion');
  await p.tocar(/^Confirmar ubicación$/);
};

const RECORRIDOS = {
  'sin-sesion': async (p) => {
    await p.ver(/Continuar con Google/);
    await p.foto('entrada');
    await p.tocar(/Continuar con Google/);
    await p.ver(/¿A dónde vas\?/);
  },
  'entrada-falla': async (p) => {
    await p.tocar(/Continuar con Google/);
    await p.ver(/Sin conexión con el servidor/);
    await p.foto('aviso');
  },
  'alta-cliente': async (p) => {
    await p.ver(/¿Cómo vas a usar la app\?/);
    await p.foto('paso1');
    await p.tocar(/Necesito viajes/);
    await p.foto('paso1-elegido');
    await p.tocar(/^Continuar$/);
    await alUbicacion(p);
    await p.ver(/¿A dónde vas\?/);
  },
  'alta-conductor': async (p) => {
    await p.tocar(/Soy conductor/);
    await p.tocar(/^Continuar$/);
    await p.ver(/Paso 2 de 3/);
    await p.foto('paso2');
    await p.tocar(/^Continuar$/);
    await p.ver(/marca la casilla/);
    await p.foto('paso2-errores');
    await p.tocar(/^Moto$/);
    await p.escribir(0, '+53 5 123 4567');
    await p.escribir(1, 'Suzuki GN 125');
    await p.escribir(2, 'p123456');
    await p.foto('paso2-escrito');
    await p.tocar(/^Otro$/);
    await p.escribir(4, 'Verde');
    await p.foto('paso2-otro-color');
    await p.tocar(/^Rojo$/);
    await p.tocar(/Mostrar mi teléfono/);
    await p.foto('paso2-listo');
    await p.tocar(/^Continuar$/);
    await alUbicacion(p);
    await p.ver(/No disponible/);
  },
  cliente: async (p) => {
    await p.ver(/¿A dónde vas/);
    await p.foto('inicio');
    // La línea sobre el mapa abre la lista.
    await p.tocar(/cerca ·/);
    await p.ver(/libres cerca/);
    await p.foto('inicio-detalles');
    await p.tocar(/^Pedir viaje a todos/);
    await p.ver(/En el mapa/);
    await p.foto('buscar');
    await p.escribir(0, 'zzz');
    await p.tocar(/Usar lo que escribí/);
    await p.ver(/Pedir ofertas/);
    await p.foto('pedir');
    await p.tocar(/^Cerrar/);
    await p.tocar(/^Conductores$/);
    await p.ver(/Yunior Pérez Muñoz/);
    await p.foto('mis-viajes');
    await p.tocar(/^Buscar conductor$/);
    await p.ver(/activaron su ficha pública/);
    await p.foto('buscar-conductor');
    await p.escribir(0, 'yunior');
    await p.ver(/En tu teléfono/);
    await p.foto('buscar-conductor-guardado');
    await p.tocar(/^Volver/);
    await p.tocar(/^Perfil$/);
    await p.ver(/Registrado como cliente/);
    await p.foto('perfil');
    await p.tocar(/cambiar$/);
    await p.ver(/Estás en Santa Clara/);
    await p.foto('cambiar-ubicacion');
    await p.tocar(/^Volver/);
    await p.tocar(/^Salir$/);
    await p.ver(/Continuar con Google/);
  },
  conductor: async (p) => {
    await p.ver(/No disponible/);
    await p.foto('inicio');
    await p.tocar(/No disponible/);
    await p.ver(/Estás disponible/);
    await p.foto('disponible');
    await p.tocar(/^Tu perfil/);
    await p.ver(/Registrado como conductor/);
    await p.ver(/Que me guarden mis clientes/);
    await p.foto('perfil');
    await p.tocar(/^Solicitudes$/);
    await p.bajar();
    await p.foto('disponible-abajo');
  },
  'licencia-caducada': async (p) => {
    await p.ver(/30 días de prueba terminaron/);
    await p.foto('licencia');
    await p.tocar(/Volver a comprobar/);
    await p.ver(/30 días de prueba terminaron/);
    await p.tocar(/^Salir$/);
    await p.ver(/Continuar con Google/);
  },
  'licencia-otro-telefono': async (p) => {
    await p.ver(/está en otro teléfono/);
    await p.foto('licencia');
  },
  'sin-red': async (p) => {
    await p.ver(/No pudimos cargar tu perfil/);
    await p.foto('perfil-no-carga');
    await p.tocar(/^Reintentar$/);
    await p.ver(/No pudimos cargar tu perfil/);
    await p.tocar(/^Salir$/);
    await p.ver(/Continuar con Google/);
  },
  'cliente-sin-red': async (p) => {
    await p.foto('inicio');
    await p.tocar(/^Sin conexión/);
    await p.ver(/No podemos ver quién hay cerca/);
    await p.foto('inicio-detalles');
    await p.tocar(/^Perfil$/);
    await p.tocar(/cambiar$/);
    await p.ver(/hace falta internet/);
    await p.foto('ubicacion');
  },
  'sin-gps': async (p) => {
    await p.foto('inicio');
    await p.tocar(/^Sin GPS/);
    await p.ver(/ubicación del teléfono está apagada/);
    await p.foto('inicio-detalles');
    await p.tocar(/^Perfil$/);
    await p.tocar(/cambiar$/);
    await p.ver(/^Sin GPS$/);
    await p.foto('ubicacion');
    await p.tocar(/^Reintentar$/);
    await p.ver(/^Sin GPS$/);
  },
};
// Los dos recorridos del alta salen del mismo escenario de la demostración.
const escenarioDe = (r) => (r.startsWith('alta-') ? 'alta' : r);

// ---------- Compilar y servir ----------

function compilar() {
  const orden = ['flutter', 'build', 'web', '--no-pub', '--debug', '--no-web-resources-cdn', '--no-wasm-dry-run',
    '-t', 'test/web/demo.dart', '-o', WEB];
  const conFvm = spawnSync('fvm', ['--version']).status === 0;
  const r = spawnSync(conFvm ? 'fvm' : orden.shift(), orden, { cwd: RAIZ, stdio: 'inherit' });
  if (r.status !== 0) process.exit(r.status ?? 1);
}

const TIPOS = {
  '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json',
  '.wasm': 'application/wasm', '.ttf': 'font/ttf', '.otf': 'font/otf', '.png': 'image/png',
};

/** Solo en esta máquina (127.0.0.1). */
function servir(puerto) {
  const s = createServer((pet, res) => {
    let ruta = decodeURIComponent(new URL(pet.url, 'http://x').pathname);
    if (ruta === '/') ruta = '/index.html';
    const archivo = join(WEB, normalize(ruta));
    if (!archivo.startsWith(WEB) || !existsSync(archivo)) return res.writeHead(404).end();
    res.writeHead(200, {
      // Tampoco en el navegador de quien la mire a mano sale nada a internet (google_sign_in_web lo intenta al arrancar).
      'content-security-policy': "default-src 'self' data: blob: 'unsafe-inline' 'unsafe-eval' 'wasm-unsafe-eval'",
      'content-type': TIPOS[extname(archivo)] ?? 'application/octet-stream', 'cache-control': 'no-cache' });
    createReadStream(archivo).pipe(res);
  });
  return new Promise((listo) => s.listen(puerto, '127.0.0.1', () => listo(s)));
}

// ---------- Chromium por su protocolo (CDP) ----------

async function abrirChromium() {
  const perfil = mkdtempSync(join(tmpdir(), 'comprobar-web-'));
  const proceso = spawn(op.chromium, [
    '--headless=new', '--remote-debugging-port=0', `--user-data-dir=${perfil}`, '--no-first-run',
    '--no-default-browser-check', '--disable-extensions', '--disable-background-networking', '--disable-sync',
    '--mute-audio', '--hide-scrollbars', '--enable-unsafe-swiftshader',
    // Ninguna petición sale de la máquina.
    '--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE 127.0.0.1',
    'about:blank',
  ], { stdio: ['ignore', 'ignore', 'pipe'] });
  const cerrar = async () => {
    if (proceso.exitCode === null) {
      const fin = new Promise((r) => proceso.once('exit', r));
      proceso.kill();
      await Promise.race([fin, dormir(5000)]);
    }
    rmSync(perfil, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
  };
  const dir = await new Promise((listo, falla) => {
    let texto = '';
    proceso.on('error', falla);
    proceso.on('exit', () => falla(new Error(`Chromium se cerró:\n${texto}`)));
    proceso.stderr.on('data', (d) => {
      texto += d;
      const m = texto.match(/ws:\/\/\S+/);
      if (m) listo(m[0]);
    });
  });
  const ws = new WebSocket(dir);
  await new Promise((r, f) => { ws.onopen = r; ws.onerror = f; });
  let n = 0;
  const esperas = new Map();
  const oyentes = new Map();
  ws.onmessage = ({ data }) => {
    const m = JSON.parse(data);
    if (m.id) {
      const { listo, falla } = esperas.get(m.id);
      esperas.delete(m.id);
      if (m.error) falla(new Error(m.error.message));
      else listo(m.result);
    } else oyentes.get(m.sessionId)?.(m);
  };
  const orden = (method, params = {}, sessionId) => new Promise((listo, falla) => {
    esperas.set(++n, { listo, falla });
    ws.send(JSON.stringify({ id: n, method, params, sessionId }));
  });
  return { orden, oyentes, cerrar };
}

/** Se ejecuta en la página: nodos de la semántica de Flutter con su texto y su sitio. */
function nodosEnPagina() {
  return [...document.querySelectorAll('flt-semantics, flt-semantics input, flt-semantics textarea')].map((e) => {
    const r = e.getBoundingClientRect();
    // Se puede tocar si en su centro no hay otra cosa y ningún contenedor (lo que se desplaza) lo recorta.
    const [cx, cy] = [r.x + r.width / 2, r.y + r.height / 2];
    const encima = document.elementFromPoint(cx, cy);
    let recortado = false;
    for (let a = e.parentElement?.closest('flt-semantics'); a; a = a.parentElement?.closest('flt-semantics')) {
      const c = a.getBoundingClientRect();
      if (c.height > 0 && (cy < c.top || cy > c.bottom)) recortado = true;
    }
    return {
      libre: !recortado && !!encima && (e.contains(encima) || encima.contains(e)),
      texto: (e.getAttribute('aria-label') || e.textContent || '').trim(),
      campo: e.matches('input, textarea'),
      x: r.x, y: r.y, w: r.width, h: r.height,
    };
  }).filter((n) => n.w > 0 && n.h > 0);
}

class Pagina {
  constructor(chrome, prefijo, avisos) {
    Object.assign(this, { chrome, prefijo, avisos, fotos: [], consola: [] });
  }

  async abrir(url, tema) {
    const { targetId } = await this.chrome.orden('Target.createTarget', { url: 'about:blank' });
    this.targetId = targetId;
    const { sessionId } = await this.chrome.orden('Target.attachToTarget', { targetId, flatten: true });
    this.cdp = (m, p) => this.chrome.orden(m, p, sessionId);
    this.chrome.oyentes.set(sessionId, (m) => this.#evento(m));
    await this.cdp('Runtime.enable');
    await this.cdp('Page.enable');
    await this.cdp('Emulation.setDeviceMetricsOverride', { width: ANCHO, height: ALTO, deviceScaleFactor: 2, mobile: false });
    await this.cdp('Emulation.setTouchEmulationEnabled', { enabled: true });
    // Flutter mira el navegador para comportarse como en Android (desplazamiento, transiciones…).
    await this.cdp('Emulation.setUserAgentOverride', {
      userAgent: 'Mozilla/5.0 (Linux; Android 11) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36',
      platform: 'Linux armv8l',
    });
    await this.cdp('Emulation.setEmulatedMedia', {
      features: [{ name: 'prefers-color-scheme', value: tema === 'oscuro' ? 'dark' : 'light' }],
    });
    await this.cdp('Page.navigate', { url });
  }

  cerrar() {
    return this.chrome.orden('Target.closeTarget', { targetId: this.targetId });
  }

  #evento(m) {
    let texto;
    if (m.method === 'Runtime.exceptionThrown') {
      const d = m.params.exceptionDetails;
      texto = d.exception?.description ?? d.text;
    } else if (m.method === 'Runtime.consoleAPICalled') {
      texto = m.params.args.map((a) => a.value ?? a.description ?? '').join(' ');
    } else return;
    this.consola.push(texto);
    if (/overflowed by|EXCEPTION CAUGHT|Uncaught|Another exception/.test(texto)) {
      const linea = texto.match(/.*overflowed by.*/)?.[0] ?? texto.split('\n').slice(0, 4).join(' ');
      const donde = texto.match(/\S+\.dart:\d+:\d+/)?.[0] ?? '';
      this.avisos.push({ foto: `tras ${this.fotos.at(-1) ?? 'abrir'}`, texto: `${linea.trim()} ${donde}`.trim() });
    }
  }

  async nodos() {
    const { result } = await this.cdp('Runtime.evaluate', { expression: `(${nodosEnPagina})()`, returnByValue: true });
    return result.value ?? [];
  }

  /** El nodo más pequeño que dice eso (los contenedores también llevan el texto de sus hijos). */
  async #buscar(regla) {
    return (await this.nodos())
      .filter((n) => regla.test(n.texto))
      .sort((a, b) => a.w * a.h - b.w * b.h)[0];
  }

  async ver(regla, ms = 45000) {
    const fin = Date.now() + ms;
    while (Date.now() < fin) {
      const n = await this.#buscar(regla);
      if (n) return n;
      await dormir(100);
    }
    throw new Error(`No aparece ${regla}`);
  }

  async #dedo(type, x, y) {
    await this.cdp('Input.dispatchTouchEvent', { type, touchPoints: type === 'touchEnd' ? [] : [{ x, y }] });
  }

  async #toque(x, y) {
    await this.#dedo('touchStart', x, y);
    await dormir(60);
    await this.#dedo('touchEnd');
    await dormir(450);
  }

  /** Arrastra `dy` puntos con el dedo desde (x, y), parando al final para que no siga por inercia. */
  async #arrastrar(x, y, dy) {
    await this.#dedo('touchStart', x, y);
    for (let i = 1; i <= 10; i++) {
      await this.#dedo('touchMove', x, y + (dy * i) / 10);
      await dormir(16);
    }
    await dormir(120);
    await this.#dedo('touchMove', x, y + dy);
    await this.#dedo('touchEnd');
    await dormir(300);
  }

  /** Desplaza hasta el final lo que haya en la mitad de la pantalla. */
  async bajar() {
    for (let i = 0; i < 4; i++) await this.#arrastrar(20, ALTO * 0.65, -220);
  }

  async #aLaVista(buscar, que) {
    for (let i = 0; i < 25; i++) {
      const n = await buscar();
      if (n?.libre) {
        // Quieto: con la máquina cargada la semántica va por detrás de lo que se ve.
        await dormir(200);
        const otra = await buscar();
        if (otra?.libre && Math.abs(otra.y - n.y) < 1 && Math.abs(otra.x - n.x) < 1) return otra;
        continue;
      }
      await this.#arrastrar(8, ALTO * 0.5, n && n.y < 0 ? 140 : -140);
    }
    throw new Error(`No se puede llegar a ${que}`);
  }

  async tocar(regla) {
    await this.ver(regla);
    const n = await this.#aLaVista(() => this.#buscar(regla), regla);
    await this.#toque(n.x + n.w / 2, n.y + n.h / 2);
  }

  async escribir(indice, texto) {
    const n = await this.#aLaVista(async () => (await this.nodos()).filter((c) => c.campo)[indice], `el campo ${indice}`);
    await this.#toque(n.x + n.w / 2, n.y + n.h / 2);
    await this.cdp('Input.insertText', { text: texto });
    // «Listo» del teclado: deja el campo (en la web, el primer toque fuera de un campo solo le quita el foco).
    for (const type of ['keyDown', 'keyUp']) {
      await this.cdp('Input.dispatchKeyEvent', { type, key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, text: type === 'keyDown' ? '\r' : undefined });
    }
    await dormir(200);
  }

  async foto(nombre) {
    await dormir(500); // que acaben las animaciones
    const archivo = `${this.prefijo}-${String(this.fotos.length + 1).padStart(2, '0')}-${nombre}.png`;
    const { data } = await this.cdp('Page.captureScreenshot', { format: 'png' });
    writeFileSync(join(SALIDA, archivo), Buffer.from(data, 'base64'));
    this.fotos.push(archivo);
  }
}

// ---------- Todo junto ----------

const elegidos = op.solo ? op.solo.split(',') : Object.keys(RECORRIDOS);
const raros = elegidos.filter((r) => !RECORRIDOS[r]);
if (raros.length) {
  console.error(`No existe: ${raros.join(', ')}. Hay: ${Object.keys(RECORRIDOS).join(', ')}`);
  process.exit(2);
}
if (!op['sin-compilar']) compilar();
const servidor = await servir(Number(op.puerto));
const base = `http://127.0.0.1:${servidor.address().port}/`;

if (op.servir) {
  console.log(`Abierta en ${base}?escenario=cliente&letra=1.4&tema=oscuro (Ctrl+C para cerrar)`);
} else {
  mkdirSync(SALIDA, { recursive: true });
  const chrome = await abrirChromium();
  for (const s of ['SIGINT', 'SIGTERM', 'SIGHUP']) process.once(s, () => chrome.cerrar().finally(() => process.exit(130)));
  const informe = [];
  try {
    for (const recorrido of elegidos) {
      for (const tema of op.tema.split(',')) {
        for (const letra of op.letra.split(',')) {
          const avisos = [];
          const p = new Pagina(chrome, `${recorrido}-${tema}-${letra}`, avisos);
          let fallo = null;
          let nodos; // lo que había en la pantalla al fallar
          try {
            await p.abrir(`${base}?escenario=${escenarioDe(recorrido)}&letra=${letra / 100}&tema=${tema}`, tema);
            await RECORRIDOS[recorrido](p);
            if (!p.consola.some((t) => t.includes('debug=true'))) throw new Error('Compilada sin asserts: no avisaría de los desbordes');
          } catch (e) {
            fallo = e.message;
            nodos = await p.nodos().catch(() => []);
            await p.foto('FALLO').catch(() => {});
          }
          await p.cerrar().catch(() => {});
          informe.push({ recorrido, tema, letra, fallo, nodos, avisos, fotos: p.fotos });
          console.log(`${fallo || avisos.length ? 'MAL' : 'ok '} ${recorrido} · ${tema} · ${letra} % · ${p.fotos.length} capturas${fallo ? ` · ${fallo}` : ''}`);
          for (const a of avisos) console.log(`      ${a.foto}: ${a.texto}`);
        }
      }
    }
  } finally {
    await chrome.cerrar();
    servidor.close();
  }
  writeFileSync(join(SALIDA, 'informe.json'), JSON.stringify(informe, null, 2));
  const mal = informe.filter((i) => i.fallo || i.avisos.length).length;
  console.log(`\n${informe.length - mal} de ${informe.length} recorridos sin fallos. Capturas en ${SALIDA}`);
  process.exitCode = mal ? 1 : 0;
}
