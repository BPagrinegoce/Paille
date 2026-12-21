-- Rubrique Transport : livraisons des chauffeurs et photos des CMR.
-- À coller dans Supabase > SQL Editor > New query, puis « Run ». On peut le relancer sans risque.
-- Ne contient aucune donnée : ce fichier peut rester public sur GitHub.
-- Il faut avoir lancé rubriques.sql avant (fonctions est_admin et a_rubrique).

-- 1) Les livraisons (même forme que les autres tables : id + data) ---------------------
create table if not exists public.transports (
  id text primary key, data jsonb not null default '{}', updated_at timestamptz default now());
alter table public.transports enable row level security;
alter table public.transports replica identity full;
grant select, insert, update, delete on public.transports to authenticated;
grant select on public.transports to service_role;
do $$ begin
  begin alter publication supabase_realtime add table public.transports; exception when others then null; end;
end $$;

drop policy if exists "tout" on public.transports;
-- un chauffeur ne voit et ne modifie que ses livraisons ; les admins voient tout
create policy "tout" on public.transports for all to authenticated
  using (public.est_admin() or (public.a_rubrique('transport') and data->>'chauffeur' = auth.uid()::text))
  with check (public.est_admin() or (public.a_rubrique('transport') and data->>'chauffeur' = auth.uid()::text));

-- 2) Les chauffeurs peuvent choisir un fournisseur ou un client sans avoir accès aux
--    rubriques Paille ou Compost : on ne leur donne que le nom, l'adresse, le téléphone et le point GPS.
create or replace function public.transport_lieux() returns table (
  id text, sorte text, nom text, commune text, adresse text, tel text, lat text, lon text, role text)
language sql stable security definer set search_path = public as $$
  select f.id, 'paille', f.data->>'nom', f.data->>'commune', f.data->>'adresse', f.data->>'tel',
         f.data->>'lat', f.data->>'lon', 'fournisseur'
    from public.fournisseurs f where public.a_rubrique('transport')
  union all
  select t.id, 'compost', t.data->>'nom', t.data->>'commune', t.data->>'adresse', t.data->>'tel',
         t.data->>'lat', t.data->>'lon', coalesce(t.data->>'role', 'fournisseur')
    from public.compost_tiers t where public.a_rubrique('transport')
$$;
revoke all on function public.transport_lieux() from public, anon;
grant execute on function public.transport_lieux() to authenticated;

-- la liste des chauffeurs (comptes qui ont la rubrique Transport), pour attribuer une livraison
create or replace function public.transport_chauffeurs() returns table (user_id uuid, nom text, email text)
language sql stable security definer set search_path = public as $$
  select p.user_id, coalesce(nullif(p.nom, ''), split_part(p.email, '@', 1)), p.email
    from public.profils p
   where public.a_rubrique('transport') and ('transport' = any(p.rubriques) or p.admin)
   order by 2
$$;
revoke all on function public.transport_chauffeurs() from public, anon;
grant execute on function public.transport_chauffeurs() to authenticated;

-- 3) Les photos de CMR : dossier privé « cmr » (personne ne peut les voir sans être connecté) ---
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('cmr', 'cmr', false, 15728640, array['image/jpeg','image/png','image/heic','image/heif','image/webp','application/pdf'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "cmr lecture" on storage.objects;
create policy "cmr lecture" on storage.objects for select to authenticated
  using (bucket_id = 'cmr' and public.a_rubrique('transport'));
drop policy if exists "cmr depot" on storage.objects;
create policy "cmr depot" on storage.objects for insert to authenticated
  with check (bucket_id = 'cmr' and public.a_rubrique('transport'));
drop policy if exists "cmr suppression" on storage.objects;
create policy "cmr suppression" on storage.objects for delete to authenticated
  using (bucket_id = 'cmr' and (public.est_admin() or owner = auth.uid()));

-- 4) Historique des livraisons (si l'historique est activé) ------------------------------
do $$ begin
  if to_regclass('public.historique') is not null then
    execute 'drop trigger if exists historique_trg on public.transports';
    execute 'create trigger historique_trg after insert or update or delete on public.transports for each row execute function public.log_historique()';
    execute 'drop policy if exists "lecture historique" on public.historique';
    execute $p$create policy "lecture historique" on public.historique for select to authenticated using (
      case table_nom
        when 'achats'       then public.a_rubrique('paille')
        when 'parcelles'    then public.a_rubrique('saison') or public.a_rubrique('paille')
        when 'fournisseurs' then public.a_rubrique('saison') or public.a_rubrique('paille')
        when 'transports'   then public.a_rubrique('transport')
        else public.a_rubrique('compost') end)$p$;
  end if;
end $$;
