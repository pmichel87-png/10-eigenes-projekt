// Gutachten-Prototyp: kleiner Webserver ohne Zusatzpakete.
// Die KI ist umschaltbar: lokal (Ollama), eigener GPU-Server (vLLM) oder OVH AI Endpoints.
// Beide sprechen dieselbe OpenAI-kompatible Schnittstelle (/v1/chat/completions).
// Datenschutz: Eingaben und Antworten werden weder gespeichert noch geloggt.

const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');

const PORT = Number(process.env.PORT || 3000);
const ZEITLIMIT_MS = Number(process.env.KI_ZEITLIMIT_SEKUNDEN || 600) * 1000;
const MAX_EINGABE_ZEICHEN = 50000;

const ZIELE = {
  lokal: {
    name: 'Lokal (Ollama)',
    url: process.env.OLLAMA_URL || 'http://127.0.0.1:11434/v1',
    modell: process.env.OLLAMA_MODELL || 'mistral-small3.2',
    schluessel: '',
  },
  gpu: {
    name: 'Eigener GPU-Server',
    url: process.env.GPU_URL || 'http://127.0.0.1:8000/v1',
    modell: process.env.GPU_MODELL || 'gutachten-modell',
    schluessel: process.env.GPU_SCHLUESSEL || '',
  },
  ovh: {
    name: 'OVH AI Endpoints',
    url: process.env.OVH_URL || 'https://oai.endpoints.kepler.ai.cloud.ovh.net/v1',
    modell: process.env.OVH_MODELL || 'Meta-Llama-3_3-70B-Instruct',
    schluessel: process.env.OVH_SCHLUESSEL || '',
  },
};
const STANDARD_ZIEL = ZIELE[process.env.KI_ZIEL] ? process.env.KI_ZIEL : 'lokal';

// Systemprompt wird bei jeder Anfrage frisch gelesen.
// Solange er den Platzhalter enthält, wird er nicht mitgeschickt.
function systemPromptLesen() {
  try {
    const text = fs.readFileSync(path.join(__dirname, 'prompt', 'system.md'), 'utf8').trim();
    if (!text || text.includes('PLATZHALTER')) return null;
    return text;
  } catch {
    return null;
  }
}

function json(res, status, daten) {
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' });
  res.end(JSON.stringify(daten));
}

function bodyLesen(req) {
  return new Promise((resolve, reject) => {
    let groesse = 0;
    const teile = [];
    req.on('data', (c) => {
      groesse += c.length;
      if (groesse > 1_000_000) { reject(new Error('zu gross')); req.destroy(); return; }
      teile.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(teile).toString('utf8')));
    req.on('error', reject);
  });
}

// Prüft, ob ein Ziel erreichbar ist (ohne Inhalte zu senden).
async function zielPruefen(ziel) {
  const z = ZIELE[ziel];
  if (ziel === 'ovh' && !z.schluessel) return { erreichbar: false, grund: 'Schlüssel fehlt in .env (OVH_SCHLUESSEL)' };
  try {
    const antwort = await fetch(`${z.url}/models`, {
      headers: z.schluessel ? { Authorization: `Bearer ${z.schluessel}` } : {},
      signal: AbortSignal.timeout(4000),
    });
    if (antwort.status === 401) return { erreichbar: false, grund: 'Schlüssel falsch oder fehlt' };
    return { erreichbar: antwort.ok, grund: antwort.ok ? '' : `Antwort ${antwort.status}` };
  } catch {
    const gruende = { gpu: 'nicht erreichbar (SSH-Tunnel offen?)', lokal: 'nicht erreichbar (läuft Ollama?)', ovh: 'nicht erreichbar (Internet?)' };
    return { erreichbar: false, grund: gruende[ziel] };
  }
}

async function entwurfErstellen(req, res) {
  let eingabe;
  try {
    eingabe = JSON.parse(await bodyLesen(req));
  } catch {
    return json(res, 400, { fehler: 'Die Eingabe konnte nicht gelesen werden.' });
  }
  const text = typeof eingabe.text === 'string' ? eingabe.text.trim() : '';
  const ziel = ZIELE[eingabe.ziel] ? eingabe.ziel : STANDARD_ZIEL;
  if (!text) return json(res, 400, { fehler: 'Bitte zuerst Falldaten eingeben.' });
  if (text.length > MAX_EINGABE_ZEICHEN) return json(res, 400, { fehler: 'Der Text ist zu lang.' });

  const z = ZIELE[ziel];
  const system = systemPromptLesen();
  const nachrichten = system
    ? [{ role: 'system', content: system }, { role: 'user', content: text }]
    : [{ role: 'user', content: text }];

  let antwort;
  try {
    antwort = await fetch(`${z.url}/chat/completions`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        ...(z.schluessel ? { Authorization: `Bearer ${z.schluessel}` } : {}),
      },
      body: JSON.stringify({ model: z.modell, messages: nachrichten, stream: true, temperature: 0.2 }),
      signal: AbortSignal.timeout(ZEITLIMIT_MS),
    });
  } catch {
    return json(res, 502, { fehler: `${z.name} ist nicht erreichbar.` });
  }
  if (!antwort.ok) {
    const meldung = antwort.status === 401 ? `Der Schlüssel für ${z.name} stimmt nicht.`
      : antwort.status === 404 ? 'Das Modell wurde auf dem Server nicht gefunden.'
      : `${z.name} hat einen Fehler gemeldet.`;
    console.log(`Fehler von ${z.name}: Status ${antwort.status}`); // nur Status, keine Inhalte
    return json(res, 502, { fehler: meldung });
  }

  // Antwort Stück für Stück als reinen Text an den Browser weiterreichen.
  res.writeHead(200, {
    'Content-Type': 'text/plain; charset=utf-8',
    'Cache-Control': 'no-store',
    'X-KI-Ziel': ziel,
    'X-Systemprompt': system ? 'ja' : 'nein',
  });
  const decoder = new TextDecoder();
  let puffer = '';
  try {
    for await (const stueck of antwort.body) {
      puffer += decoder.decode(stueck, { stream: true });
      const zeilen = puffer.split('\n');
      puffer = zeilen.pop();
      for (const zeile of zeilen) {
        const t = zeile.trim();
        if (!t.startsWith('data:')) continue;
        const daten = t.slice(5).trim();
        if (daten === '[DONE]') continue;
        try {
          const teil = JSON.parse(daten).choices?.[0]?.delta?.content;
          if (teil) res.write(teil);
        } catch { /* unvollständige Zeile ignorieren */ }
      }
    }
  } catch {
    res.write('\n\n[Die Verbindung zur KI wurde unterbrochen.]');
  }
  res.end();
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://x');
  try {
    if (req.method === 'GET' && url.pathname === '/') {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      return res.end(fs.readFileSync(path.join(__dirname, 'public', 'index.html')));
    }
    if (req.method === 'GET' && url.pathname === '/api/status') {
      const [lokal, gpu, ovh] = await Promise.all([zielPruefen('lokal'), zielPruefen('gpu'), zielPruefen('ovh')]);
      return json(res, 200, {
        standard: STANDARD_ZIEL,
        systemprompt: Boolean(systemPromptLesen()),
        ziele: {
          lokal: { name: ZIELE.lokal.name, modell: ZIELE.lokal.modell, ...lokal },
          gpu: { name: ZIELE.gpu.name, modell: ZIELE.gpu.modell, ...gpu },
          ovh: { name: ZIELE.ovh.name, modell: ZIELE.ovh.modell, ...ovh },
        },
      });
    }
    if (req.method === 'POST' && url.pathname === '/api/entwurf') {
      return await entwurfErstellen(req, res);
    }
    json(res, 404, { fehler: 'Nicht gefunden.' });
  } catch {
    if (!res.headersSent) json(res, 500, { fehler: 'Unerwarteter Fehler.' });
    else res.end();
  }
});

server.listen(PORT, () => {
  console.log(`Gutachten-Prototyp läuft. Aktive KI: ${ZIELE[STANDARD_ZIEL].name}`);
  console.log(`  Laptop:  http://localhost:${PORT}`);
  for (const netz of Object.values(os.networkInterfaces()).flat()) {
    if (netz && netz.family === 'IPv4' && !netz.internal) console.log(`  Handy:   http://${netz.address}:${PORT}`);
  }
});
