// Envoie chaque matin à 8 h (heure de Paris) les relances du jour aux téléphones abonnés.
// Lancé par .github/workflows/relances-matin.yml. Clé secrète : secret GitHub SUPABASE_SERVICE_ROLE_KEY.
import fs from 'node:fs';
import webpush from 'web-push';

const cfg = fs.readFileSync(new URL('../config.js', import.meta.url), 'utf8');
const URL_ = (cfg.match(/url:\s*"([^"]+)"/) || [])[1];
const KEY = process.env.SUPABASE_SERVICE_ROLE_KEY;
const DEMO = process.env.MODE === 'demo';
const TEST = process.env.MODE === 'test' || DEMO;
if (!URL_ || !KEY) { console.error('Il manque le secret GitHub SUPABASE_SERVICE_ROLE_KEY.'); process.exit(1); }

const H = { apikey: KEY, 'Content-Type': 'application/json', ...(KEY.startsWith('ey') ? { Authorization: 'Bearer ' + KEY } : {}) };
const api = async (path, opt = {}) => {
  const r = await fetch(URL_ + '/rest/v1/' + path, { ...opt, headers: { ...H, ...(opt.headers || {}) } });
  if (!r.ok && r.status !== 409) throw new Error(path + ' → ' + r.status + ' ' + (await r.text()));
  return r;
};

// --- heure de Paris
const paris = d => Object.fromEntries(new Intl.DateTimeFormat('fr-FR', { timeZone: 'Europe/Paris', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).formatToParts(d).map(p => [p.type, p.value]));
const p = paris(new Date());
const today = `${p.year}-${p.month}-${p.day}`;
const minsNow = +p.hour * 60 + +p.minute, target = 8 * 60;
if (!TEST) {
  const wait = target - minsNow;
  if (wait > 25 || wait < -90) { console.log(`Il est ${p.hour}:${p.minute} à Paris : pas l'heure, rien à faire.`); process.exit(0); }
  if (wait > 0) { console.log(`Attente de ${wait} min jusqu'à 8 h.`); await new Promise(r => setTimeout(r, wait * 60000)); }
}

// --- clés d'envoi (créées au premier passage)
let conf = await (await api('push_config?id=eq.1&select=vapid_public,vapid_private')).json();
if (!conf.length) {
  const k = webpush.generateVAPIDKeys();
  await api('push_config', { method: 'POST', body: JSON.stringify({ id: 1, vapid_public: k.publicKey, vapid_private: k.privateKey }) });
  conf = await (await api('push_config?id=eq.1&select=vapid_public,vapid_private')).json();
  console.log('Clés de notification créées.');
}
webpush.setVapidDetails('mailto:paing.simon@gmail.com', conf[0].vapid_public, conf[0].vapid_private);

// --- une seule fois par matin
if (!TEST) {
  const r = await api('push_journal', { method: 'POST', body: JSON.stringify({ jour: today }) });
  if (r.status === 409) { console.log('Déjà envoyé ce matin.'); process.exit(0); }
}

// --- relances du jour
const rows = async t => (await (await api(t + '?select=id,data&limit=10000')).json()).map(r => ({ ...r.data, id: r.id }));
const [F, A, subs, prof] = await Promise.all([rows('fournisseurs'), rows('achats'),
  (await api('push_abonnements?select=endpoint,user_id,sub')).json(), (await api('profils?select=user_id,admin,rubriques')).json()]);
const camp = d => { if (!d) return ''; const [y, m] = d.split('-').map(Number); return String(m >= 9 ? y + 1 : y); };
const Y = camp(today);
const dd = d => Math.round((new Date(today + 'T12:00Z') - new Date(d + 'T12:00Z')) / 864e5);
const done = f => (f.stY || {})[Y] === 'vertf' || A.some(a => a.fid === f.id && camp(a.date) === Y && (a.statut === 's' || a.statut === 'v'));
let L = F.filter(f => f.relance && f.relance <= today && !done(f)).sort((a, b) => a.relance.localeCompare(b.relance));
if (DEMO) { // exemple : 3 vrais fournisseurs non achetés, dont un en retard
  const shift = n => { const d = new Date(today + 'T12:00Z'); d.setUTCDate(d.getUTCDate() - n); return d.toISOString().slice(0, 10); };
  L = F.filter(f => !done(f) && f.nom).sort(() => Math.random() - .5).slice(0, 3).map((f, i) => ({ ...f, relance: shift(i === 0 ? 2 : 0) }));
}
const enCours = A.filter(a => camp(a.date) === Y && (a.statut || 'a') === 'a').length;
console.log(`${L.length} relance(s), ${enCours} achat(s) en cours, ${subs.length} téléphone(s) abonné(s).`);
// --- prospects transport à relancer (admins seulement) ; table facultative
let TPR = [];
try { TPR = (await rows('transport_prospects')).filter(x => x.relance && x.relance <= today && x.etape !== 'non' && x.etape !== 'client'); } catch (e) { console.log('Pas de prospection transport :', e.message.slice(0, 80)); }
if (DEMO && !TPR.length) TPR = [{ nom: 'Coopérative (exemple)', relance: today }];
console.log(`${TPR.length} prospect(s) transport à relancer.`);
if (TPR.length) {
  const nm = TPR.slice(0, 6).map(x => x.nom + (dd(x.relance) > 0 ? ` (retard ${dd(x.relance)} j)` : '')).join(', ') + (TPR.length > 6 ? ` et ${TPR.length - 6} autres` : '');
  const pl = JSON.stringify({ title: DEMO ? 'BP Agrinégoce (exemple)' : 'BP Agrinégoce', body: `Prospection transport : ${TPR.length} à relancer · ${nm}`, url: './#t-prosp', tag: 'prosp-' + today });
  const adm = new Set(prof.filter(x => x.admin).map(x => x.user_id));
  for (const s of subs) { if (!adm.has(s.user_id)) continue;
    try { await webpush.sendNotification(s.sub, pl, { TTL: 6 * 3600, urgency: 'normal' }); } catch (e) { console.error('Envoi prospection raté :', e.statusCode || e.message); } }
}

if (!L.length && !TEST) { console.log('Rien à relancer : pas de notification.'); process.exit(0); }

const names = L.slice(0, 6).map(f => { const n = dd(f.relance); return f.nom + (n > 0 ? ` (retard ${n} j)` : ''); });
const body = L.length
  ? names.join(', ') + (L.length > 6 ? ` et ${L.length - 6} autres` : '') + (enCours ? ` · ${enCours} achat${enCours > 1 ? 's' : ''} en cours` : '')
  : 'Test : rien à relancer aujourd’hui.';
const head = L.length ? `${L.length} relance${L.length > 1 ? 's' : ''} aujourd’hui : ` : '';
const payload = JSON.stringify({ title: DEMO ? 'BP Agrinégoce (exemple)' : 'BP Agrinégoce', body: head + body, url: './#tableau', tag: 'relances-' + today });

const ok = new Set(prof.filter(x => x.admin || (x.rubriques || []).includes('paille')).map(x => x.user_id));
let n = 0;
for (const s of subs) {
  if (!ok.has(s.user_id)) continue;
  try { await webpush.sendNotification(s.sub, payload, { TTL: 6 * 3600, urgency: 'normal' }); n++; }
  catch (e) {
    if (e.statusCode === 404 || e.statusCode === 410) { await api('push_abonnements?endpoint=eq.' + encodeURIComponent(s.endpoint), { method: 'DELETE' }); console.log('Abonnement expiré supprimé.'); }
    else console.error('Envoi raté :', e.statusCode, e.body || e.message);
  }
}
console.log(`${n} notification(s) envoyée(s).`);
