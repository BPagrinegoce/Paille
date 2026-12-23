-- Rubrique Facturation : factures, avoirs et coordonnées de l'entreprise.
-- À coller dans Supabase > SQL Editor > New query, puis « Run ». On peut le relancer sans risque.
-- Ne contient aucune donnée : ce fichier peut rester public sur GitHub.
-- Il faut avoir lancé rubriques.sql avant (fonction a_rubrique), et vente.sql pour facturer les ventes.

create table if not exists public.factures (
  id text primary key, data jsonb not null default '{}', updated_at timestamptz default now());
create table if not exists public.facture_reglages (
  id text primary key, data jsonb not null default '{}', updated_at timestamptz default now());
create unique index if not exists factures_numero on public.factures ((data->>'numero')) where data->>'numero' is not null;

do $$ declare t text; begin
  foreach t in array array['factures','facture_reglages'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I replica identity full', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    begin execute format('alter publication supabase_realtime add table public.%I', t); exception when others then null; end;
    execute format('drop policy if exists "tout" on public.%I', t);
    execute format('create policy "tout" on public.%I for all to authenticated using (public.a_rubrique(''facturation'')) with check (public.a_rubrique(''facturation''))', t);
  end loop;
  -- la facturation lit les clients et les ventes, et passe une vente en « facturé » ou « payé »
  if to_regclass('public.vente_clients') is not null then
    execute 'drop policy if exists "facturation" on public.vente_clients';
    execute 'create policy "facturation" on public.vente_clients for select to authenticated using (public.a_rubrique(''facturation''))';
    execute 'drop policy if exists "facturation" on public.vente_ventes';
    execute 'create policy "facturation" on public.vente_ventes for all to authenticated using (public.a_rubrique(''facturation'')) with check (public.a_rubrique(''facturation''))';
    execute 'drop policy if exists "facturation" on public.vente_achats';
    execute 'create policy "facturation" on public.vente_achats for all to authenticated using (public.a_rubrique(''facturation'')) with check (public.a_rubrique(''facturation''))';
  end if;
end $$;
-- factures d'achat (autofacturation) : lecture des fournisseurs et des achats de paille
drop policy if exists "facturation" on public.fournisseurs;
create policy "facturation" on public.fournisseurs for select to authenticated using (public.a_rubrique('facturation'));
drop policy if exists "facturation" on public.achats;
create policy "facturation" on public.achats for select to authenticated using (public.a_rubrique('facturation'));

-- Une facture validée ne peut plus être ni modifiée ni supprimée (sauf envoyée, payée, avoir) ----------
create or replace function public.facture_verrou() returns trigger
language plpgsql set search_path = public as $$
declare libre text[] := array['envoyeLe','accepteLe','payeLe','avoirId'];
begin
  if current_setting('bp.facture', true) = 'oui' then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  if tg_op = 'INSERT' then
    if new.data->>'numero' is not null and not exists (select 1 from public.factures where id = new.id) then
      raise exception 'Le numéro de facture est donné par la base.';
    end if;
    return new;
  end if;
  if old.data->>'numero' is null then
    if tg_op = 'UPDATE' and new.data->>'numero' is not null then raise exception 'Le numéro de facture est donné par la base.'; end if;
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  if tg_op = 'DELETE' then raise exception 'Facture validée : elle ne peut pas être supprimée. Fais un avoir.'; end if;
  if new.id <> old.id or (new.data - libre) is distinct from (old.data - libre) then
    raise exception 'Facture validée : elle ne peut plus être modifiée. Fais un avoir.';
  end if;
  return new;
end $$;
drop trigger if exists facture_verrou_trg on public.factures;
create trigger facture_verrou_trg before insert or update or delete on public.factures
  for each row execute function public.facture_verrou();

-- Validation : donne le numéro suivant, la date du jour et l'échéance ----------------------------------
create or replace function public.facture_valider(p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f jsonb; r jsonb; jour date := (now() at time zone 'Europe/Paris')::date; a int; k int; se text := '';
begin
  if not public.a_rubrique('facturation') then raise exception 'Accès refusé'; end if;
  perform pg_advisory_xact_lock(7426001);            -- une validation à la fois : pas de doublon, pas de trou
  select data into f from public.factures where id = p_id for update;
  if f is null then raise exception 'Facture introuvable'; end if;
  if f->>'numero' is not null then return f; end if;
  if jsonb_array_length(coalesce(f->'lignes','[]')) = 0 then raise exception 'La facture n''a aucune ligne.'; end if;
  select data into r from public.facture_reglages where id = 'entreprise';
  if coalesce(r->>'nom','') = '' or coalesce(r->>'siret','') = '' then raise exception 'Remplis d''abord les réglages de l''entreprise.'; end if;
  a := extract(year from jour);
  -- facture faite à la place d'un fournisseur : une suite de numéros par fournisseur (son SIREN)
  if f->>'achat' = 'true' then
    se := left(coalesce(f->'cli'->>'siren',''), 9);
    if se !~ '^\d{9}$' then raise exception 'Il manque le SIREN du fournisseur.'; end if;
  end if;
  select coalesce(max((data->>'n')::int), 0) into k from public.factures where data->>'an' = a::text and coalesce(data->>'serie','') = se;
  if se = '' and r->>'departAn' = a::text and coalesce(r->>'depart','') ~ '^\d+$' then k := greatest(k, (r->>'depart')::int); end if;
  k := k + 1;
  f := f || jsonb_build_object('an', a, 'n', k, 'serie', se,
    'numero', case when se <> '' then 'AF' || se || '-' || lpad((a % 100)::text, 2, '0') || lpad(k::text, 4, '0') else coalesce(r->>'prefixe','') || lpad((a % 100)::text, 2, '0') || lpad(k::text, 8, '0') end,
    'date', jour, 'echeance', jour + coalesce(nullif(f->>'delai','')::int, 30),
    'valideLe', now(), 'em', r - array['depart','departAn']);
  perform set_config('bp.facture','oui',true);
  update public.factures set data = f, updated_at = now() where id = p_id;
  perform set_config('bp.facture','',true);
  return f;
end $$;
revoke all on function public.facture_valider(text) from public, anon;
grant execute on function public.facture_valider(text) to authenticated;

-- Historique : qui a changé quoi, visible seulement par la bonne rubrique ------------------------------
do $$ declare t text; begin
  if to_regclass('public.historique') is not null then
    foreach t in array array['factures','facture_reglages'] loop
      execute format('drop trigger if exists historique_trg on public.%I', t);
      execute format('create trigger historique_trg after insert or update or delete on public.%I for each row execute function public.log_historique()', t);
    end loop;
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
