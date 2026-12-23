-- Rubrique Vente : clients, ventes de paille, et achat-revente (paille achetée déjà faite).
-- À coller dans Supabase > SQL Editor > New query, puis « Run ». On peut le relancer sans risque.
-- Ne contient aucune donnée : ce fichier peut rester public sur GitHub.
-- Il faut avoir lancé rubriques.sql avant (fonction a_rubrique).

create table if not exists public.vente_clients (
  id text primary key, data jsonb not null default '{}', updated_at timestamptz default now());
create table if not exists public.vente_ventes (
  id text primary key, data jsonb not null default '{}', updated_at timestamptz default now());
create table if not exists public.vente_achats (
  id text primary key, data jsonb not null default '{}', updated_at timestamptz default now());

do $$ declare t text; begin
  foreach t in array array['vente_clients','vente_ventes','vente_achats'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I replica identity full', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    begin execute format('alter publication supabase_realtime add table public.%I', t); exception when others then null; end;
    -- seuls les comptes qui ont la rubrique Vente (et les admins) voient et modifient
    execute format('drop policy if exists "tout" on public.%I', t);
    execute format('create policy "tout" on public.%I for all to authenticated using (public.a_rubrique(''vente'')) with check (public.a_rubrique(''vente''))', t);
    -- historique : qui a changé quoi
    if to_regclass('public.historique') is not null then
      execute format('drop trigger if exists historique_trg on public.%I', t);
      execute format('create trigger historique_trg after insert or update or delete on public.%I for each row execute function public.log_historique()', t);
    end if;
  end loop;
end $$;

-- Historique : chacun ne voit que celui de ses rubriques
do $$ begin
  if to_regclass('public.historique') is not null then
    execute 'drop policy if exists "lecture historique" on public.historique';
    execute $p$create policy "lecture historique" on public.historique for select to authenticated using (
      case table_nom
        when 'achats'        then public.a_rubrique('paille')
        when 'parcelles'     then public.a_rubrique('saison') or public.a_rubrique('paille')
        when 'fournisseurs'  then public.a_rubrique('saison') or public.a_rubrique('paille')
        when 'transports'    then public.a_rubrique('transport')
        when 'vente_clients' then public.a_rubrique('vente')
        when 'vente_ventes'  then public.a_rubrique('vente')
        when 'vente_achats'  then public.a_rubrique('vente')
        when 'factures'      then public.a_rubrique('facturation')
        when 'facture_reglages' then public.a_rubrique('facturation')
        else public.a_rubrique('compost') end)$p$;
  end if;
end $$;
