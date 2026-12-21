-- Saison > Stockage : lieux de stockage des bottes et mouvements de stock (entrées, sorties, chargements des camions).
-- À coller dans Supabase > SQL Editor > New query, puis « Run ». On peut le relancer sans risque.
-- Ne contient aucune donnée : ce fichier peut rester public sur GitHub.
-- Il faut avoir lancé rubriques.sql avant (fonctions est_admin et a_rubrique).

-- 1) Les lieux de stockage : la rubrique Saison les gère ; les chauffeurs (Transport) les voient pour charger
create table if not exists public.stockages (
  id text primary key, data jsonb not null default '{}', updated_at timestamptz default now());
create table if not exists public.stock_mvts (
  id text primary key, data jsonb not null default '{}', updated_at timestamptz default now());
alter table public.stockages enable row level security;
alter table public.stock_mvts enable row level security;
alter table public.stockages replica identity full;
alter table public.stock_mvts replica identity full;
grant select, insert, update, delete on public.stockages, public.stock_mvts to authenticated;
do $$ begin
  begin alter publication supabase_realtime add table public.stockages; exception when others then null; end;
  begin alter publication supabase_realtime add table public.stock_mvts; exception when others then null; end;
end $$;

drop policy if exists "lecture" on public.stockages;
create policy "lecture" on public.stockages for select to authenticated
  using (public.est_admin() or public.a_rubrique('saison') or public.a_rubrique('transport'));
drop policy if exists "ecriture" on public.stockages;
create policy "ecriture" on public.stockages for all to authenticated
  using (public.est_admin() or public.a_rubrique('saison')) with check (public.est_admin() or public.a_rubrique('saison'));

-- 2) Les mouvements : entrées et sorties saisies dans Saison, et chargements faits par les camions
drop policy if exists "tout" on public.stock_mvts;
create policy "tout" on public.stock_mvts for all to authenticated
  using (public.est_admin() or public.a_rubrique('saison') or public.a_rubrique('transport'))
  with check (public.est_admin() or public.a_rubrique('saison') or public.a_rubrique('transport'));
