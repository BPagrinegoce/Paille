-- Transport : onglet Prospection (entreprises à démarcher) + chaque chauffeur ne voit que ses livraisons.
-- À coller dans Supabase > SQL Editor > New query, puis « Run ». On peut le relancer sans risque.
-- Ne contient aucune donnée : ce fichier peut rester public sur GitHub.
-- Il faut avoir lancé rubriques.sql avant (fonction est_admin).
-- Réservé aux administrateurs : les chauffeurs ne voient pas cette liste.

create table if not exists public.transport_prospects (
  id text primary key, data jsonb not null default '{}', updated_at timestamptz default now());
alter table public.transport_prospects enable row level security;
alter table public.transport_prospects replica identity full;
grant select, insert, update, delete on public.transport_prospects to authenticated;
grant select on public.transport_prospects to service_role;   -- pour les relances de 8 h
do $$ begin
  begin alter publication supabase_realtime add table public.transport_prospects; exception when others then null; end;
end $$;

drop policy if exists "admin" on public.transport_prospects;
create policy "admin" on public.transport_prospects for all to authenticated
  using (public.est_admin()) with check (public.est_admin());

-- Livraisons : chaque chauffeur ne voit que les siennes, les admins voient tout ----------
drop policy if exists "tout" on public.transports;
create policy "tout" on public.transports for all to authenticated
  using (public.est_admin() or (public.a_rubrique('transport') and data->>'chauffeur' = auth.uid()::text))
  with check (public.est_admin() or (public.a_rubrique('transport') and data->>'chauffeur' = auth.uid()::text));
