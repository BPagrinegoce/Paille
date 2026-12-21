// Fonction Supabase « notifier » : envoie tout de suite une notification aux téléphones d'un chauffeur.
// Appelée par l'appli (onglet Transport > Attribution). Seul un administrateur peut l'utiliser.
// Aucune clé dans ce fichier : Supabase fournit lui-même SUPABASE_URL et SUPABASE_SERVICE_ROLE_KEY.
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (o: unknown, status = 200) =>
  new Response(JSON.stringify(o), { status, headers: { ...CORS, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    // clé secrète fournie par Supabase (ancienne « service_role » ou nouvelle « sb_secret_… »)
    let key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
    if (!key) { try { const k = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}"); key = (Object.values(k)[0] as string) || ""; } catch (_) { /* rien */ } }
    const sb = createClient(Deno.env.get("SUPABASE_URL")!, key);
    // qui appelle ? (le jeton de connexion de la personne)
    const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    const { data: u, error: eu } = await sb.auth.getUser(jwt);
    if (eu || !u?.user) return json({ error: "Connexion requise" }, 401);
    const { data: me } = await sb.from("profils").select("admin").eq("user_id", u.user.id).maybeSingle();
    if (!me?.admin) return json({ error: "Réservé aux administrateurs" }, 403);

    const { chauffeur, title, body, url, tag } = await req.json();
    if (!chauffeur || !body) return json({ error: "chauffeur et body obligatoires" }, 400);

    const { data: conf } = await sb.from("push_config").select("vapid_public,vapid_private").eq("id", 1).maybeSingle();
    if (!conf) return json({ error: "Clés de notification absentes : lance une fois l'action GitHub « Relances du matin »." }, 500);
    webpush.setVapidDetails("mailto:paing.simon@gmail.com", conf.vapid_public, conf.vapid_private);

    const { data: subs } = await sb.from("push_abonnements").select("endpoint,sub").eq("user_id", chauffeur);
    const payload = JSON.stringify({ title: title || "BP Agrinégoce", body, url: url || "./#t-perso", tag: tag || "transport" });
    let sent = 0;
    for (const s of subs || []) {
      try { await webpush.sendNotification(s.sub, payload, { TTL: 24 * 3600, urgency: "high" }); sent++; }
      catch (e) {
        const code = (e as { statusCode?: number }).statusCode;
        if (code === 404 || code === 410) await sb.from("push_abonnements").delete().eq("endpoint", s.endpoint);
      }
    }
    return json({ sent, phones: (subs || []).length });
  } catch (e) {
    return json({ error: String((e as Error).message || e) }, 500);
  }
});
