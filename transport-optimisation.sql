-- Transport : onglet Optimisation (lieux de départ, transports à faire, réglages de prix).
-- À coller dans Supabase > SQL Editor > New query, puis « Run ». On peut le relancer sans risque.
-- Ne contient aucune donnée : ce fichier peut rester public sur GitHub.
-- Il faut avoir lancé rubriques.sql avant (fonction est_admin).
-- Réservé aux administrateurs : les chauffeurs ne voient ni cet onglet ni les prix.

create table if not exists public.transport_optim (
  id text primary key, data jsonb not null default '{}', updated_at timestamptz default now());
alter table public.transport_optim enable row level security;
alter table public.transport_optim replica identity full;
grant select, insert, update, delete on public.transport_optim to authenticated;
do $$ begin
  begin alter publication supabase_realtime add table public.transport_optim; exception when others then null; end;
end $$;

drop policy if exists "admin" on public.transport_optim;
create policy "admin" on public.transport_optim for all to authenticated
  using (public.est_admin()) with check (public.est_admin());
