-- Notifications du matin (relances du jour).
-- À coller dans Supabase > SQL Editor > New query, puis « Run ». On peut le relancer sans risque.
-- Ne contient aucune donnée ni aucune clé : ce fichier peut rester public sur GitHub.

-- 1) Les téléphones qui ont activé les notifications (chacun ne voit que les siens)
create table if not exists public.push_abonnements (
  endpoint  text primary key,
  user_id   uuid not null default auth.uid() references auth.users(id) on delete cascade,
  sub       jsonb not null,
  cree_le   timestamptz not null default now()
);
alter table public.push_abonnements enable row level security;
drop policy if exists "mes abonnements" on public.push_abonnements;
create policy "mes abonnements" on public.push_abonnements
  for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
grant select, insert, update, delete on public.push_abonnements to authenticated;

-- 2) Les clés d'envoi (créées automatiquement par GitHub au premier envoi ; personne ne les lit depuis l'appli)
create table if not exists public.push_config (
  id            int primary key default 1 check (id = 1),
  vapid_public  text not null,
  vapid_private text not null
);
alter table public.push_config enable row level security;

-- 3) Le journal des envois (pour ne jamais envoyer deux fois le même matin)
create table if not exists public.push_journal (
  jour      date primary key,
  envoye_le timestamptz not null default now()
);
alter table public.push_journal enable row level security;

grant all on public.push_abonnements, public.push_config, public.push_journal to service_role;
-- l'envoi automatique doit pouvoir lire les fiches pour calculer les relances
grant select on public.fournisseurs, public.achats, public.parcelles, public.profils to service_role;

-- 4) L'appli lit seulement la clé publique
create or replace function public.vapid_public() returns text
language sql stable security definer set search_path = public as $$
  select vapid_public from public.push_config where id = 1
$$;
revoke all on function public.vapid_public() from public, anon;
grant execute on function public.vapid_public() to authenticated;
