// Fonction Supabase « itineraire » : calcule un trajet poids lourd qui évite les ponts et passages
// trop bas pour la hauteur du camion (service OpenRouteService, carte OpenStreetMap).
// Appelée par l'appli (Transport > bouton Itinéraire). Il faut être connecté avec la rubrique Transport.
// Aucune clé dans ce fichier : la clé OpenRouteService est dans le secret Supabase ORS_KEY.
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (o: unknown, status = 200) =>
  new Response(JSON.stringify(o), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const okPt = (p: unknown) => Array.isArray(p) && p.length === 2 && p.every((x) => typeof x === "number" && isFinite(x)) &&
  Math.abs(p[0] as number) <= 180 && Math.abs(p[1] as number) <= 90;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    let key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
    if (!key) { try { const k = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}"); key = (Object.values(k)[0] as string) || ""; } catch (_) { /* rien */ } }
    const sb = createClient(Deno.env.get("SUPABASE_URL")!, key);
    const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    const { data: u, error: eu } = await sb.auth.getUser(jwt);
    if (eu || !u?.user) return json({ error: "Connexion requise" }, 401);
    const { data: me } = await sb.from("profils").select("admin,rubriques").eq("user_id", u.user.id).maybeSingle();
    if (!me?.admin && !(me?.rubriques || []).includes("transport")) return json({ error: "Réservé à la rubrique Transport" }, 403);

    const ors = Deno.env.get("ORS_KEY");
    if (!ors) return json({ error: "Il manque le secret ORS_KEY dans Supabase (Edge Functions > Secrets)." }, 500);

    const { from, to, height, weight } = await req.json();   // from/to : [lon, lat] ; height en m ; weight en t
    if (!okPt(from) || !okPt(to)) return json({ error: "Départ ou arrivée invalide" }, 400);
    const h = Number(height);
    if (!(h > 1 && h < 6)) return json({ error: "Hauteur du camion invalide (entre 1 et 6 m)" }, 400);
    const restrictions: Record<string, number> = { height: Math.round(h * 100) / 100 };
    const w = Number(weight); if (w > 0 && w < 60) restrictions.weight = Math.round(w * 10) / 10;

    // nouvelle adresse HeiGIT (api.openrouteservice.org est abandonnée)
    const body = JSON.stringify({ coordinates: [from, to], language: "fr", instructions: true,
      options: { vehicle_type: "hgv", profile_params: { restrictions } } });
    const call = (u: string) => fetch(u, { method: "POST", body,
      headers: { Authorization: ors, "Content-Type": "application/json", Accept: "application/geo+json" } });
    let r = await call("https://api.heigit.org/openrouteservice/v2/directions/driving-hgv/geojson");
    if (r.status === 404 || r.status === 410) r = await call("https://api.openrouteservice.org/v2/directions/driving-hgv/geojson");
    const j = await r.json().catch(() => ({}));
    if (!r.ok) return json({ error: "OpenRouteService : " + (j?.error?.message || j?.error || r.status) }, 502);
    const f = j.features?.[0];
    if (!f) return json({ error: "Aucun trajet trouvé pour ce camion" }, 404);
    const steps = (f.properties?.segments || []).flatMap((s: { steps?: unknown[] }) => s.steps || [])
      .map((s: { distance: number; duration: number; way_points: number[]; name?: string }) => ({ d: s.distance, t: s.duration, w: s.way_points, n: s.name || "" }));
    return json({ coords: f.geometry.coordinates, steps, km: (f.properties?.summary?.distance || 0) / 1000,
      min: (f.properties?.summary?.duration || 0) / 60, restrictions });
  } catch (e) {
    return json({ error: String((e as Error).message || e) }, 500);
  }
});
