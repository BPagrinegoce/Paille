-- Tableaux lisibles pour l'export CSV depuis Supabase.
-- À coller dans Supabase > SQL Editor > New query, puis « Run ». On peut le relancer sans risque.
-- Ne contient aucune donnée : ce fichier peut rester public sur GitHub.
--
-- Ensuite : Table Editor > choisis « export_fournisseurs », « export_achats » ou « export_parcelles »
-- (sous « Views ») > bouton « Export » > « Export to CSV ».
-- Les vues respectent les droits : chacun ne voit que ce que ses rubriques lui permettent.

-- texte -> nombre (accepte la virgule, ignore ce qui n'est pas un nombre)
create or replace function public.en_nombre(t text) returns numeric
language plpgsql immutable as $$
begin
  return nullif(replace(trim(t), ',', '.'), '')::numeric;
exception when others then
  return null;
end $$;

-- saison : de septembre n-1 à août n = saison n
create or replace function public.saison_de(d text) returns int
language plpgsql immutable as $$
declare x date;
begin
  x := nullif(d, '')::date;
  return extract(year from x)::int + case when extract(month from x) >= 9 then 1 else 0 end;
exception when others then
  return null;
end $$;

create or replace function public.statut_lib(s text) returns text
language sql immutable as $$
  select case coalesce(s, '')
    when 'vertf' then 'Paille achetée'   when 'vert'  then 'Paille achetée'
    when 'jaune' then 'Peut-être'        when 'marron' then 'Prospectus laissé'
    when 'bleu'  then 'Vu personne'      when 'orange' then 'Pas intéressé'
    when 'rouge' then 'Pas intéressé'    else 'Sans statut' end
$$;

create or replace function public.jour(d text) returns date
language plpgsql immutable as $$
begin
  return nullif(d, '')::date;
exception when others then
  return null;
end $$;

-- 1) Fournisseurs --------------------------------------------------------------------
drop view if exists public.export_fournisseurs;
create view public.export_fournisseurs with (security_invoker = true) as
select
  f.data->>'nom'                                        as "Nom",
  case when exists (select 1 from public.achats a
                    where a.data->>'fid' = f.id and a.data->>'statut' in ('s','v'))
       then 'Fournisseur' else 'Prospect' end           as "Type",
  public.statut_lib(coalesce(f.data->'stY'->>'2026', f.data->>'statut')) as "Statut 2026",
  public.statut_lib(f.data->'stY'->>'2027')             as "Statut 2027",
  f.data->>'tel'                                        as "Téléphone",
  f.data->>'email'                                      as "E-mail",
  f.data->>'adresse'                                    as "Adresse",
  f.data->>'cp'                                         as "Code postal",
  f.data->>'commune'                                    as "Commune",
  f.data->>'types'                                      as "Types de paille",
  public.en_nombre(f.data->>'ha')                       as "Surface (ha)",
  public.en_nombre(f.data->>'tonnes')                   as "Tonnage (t)",
  public.en_nombre(f.data->>'tha')                      as "Rendement (t/ha)",
  public.en_nombre(f.data->>'dispo')                    as "Dispo estimée (t)",
  public.en_nombre(f.data->>'prix')                     as "Prix demandé (€/t)",
  public.jour(f.data->>'contact')                       as "Dernier contact",
  public.jour(f.data->>'relance')                       as "Prochaine relance",
  (select h->>'t' from jsonb_array_elements(coalesce(f.data->'hist','[]'::jsonb)) with ordinality e(h, n)
     where coalesce(h->>'t','') <> '' order by n desc limit 1) as "Dernière note de contact",
  f.data->>'notes'                                      as "Notes",
  (f.data->>'lat')                                      as "Latitude",
  (f.data->>'lon')                                      as "Longitude"
from public.fournisseurs f
order by lower(f.data->>'nom');

-- 2) Achats --------------------------------------------------------------------------
drop view if exists public.export_achats;
create view public.export_achats with (security_invoker = true) as
select
  public.saison_de(a.data->>'date')                     as "Saison",
  public.jour(a.data->>'date')                          as "Date",
  f.data->>'nom'                                        as "Fournisseur",
  f.data->>'commune'                                    as "Commune",
  a.data->>'type'                                       as "Paille",
  public.en_nombre(a.data->>'ha')                       as "Surface (ha)",
  public.en_nombre(a.data->>'t')                        as "Tonnage (t)",
  public.en_nombre(a.data->>'prix')                     as "Prix (€/t)",
  round(public.en_nombre(a.data->>'t') * public.en_nombre(a.data->>'prix'), 2) as "Total (€)",
  case when a.data->>'acv' = 'false' then null
       else round(public.en_nombre(a.data->>'ha') * public.en_nombre(a.data->>'prix'), 2) end as "Acompte 1 t/ha (€)",
  case a.data->>'statut' when 's' then 'Contrat signé' when 'v' then 'Validé sans contrat'
       else 'En cours' end                              as "Statut",
  public.jour(a.data->>'valid')                         as "Validé le",
  a.data->>'notes'                                      as "Notes"
from public.achats a
left join public.fournisseurs f on f.id = a.data->>'fid'
order by public.jour(a.data->>'date'), f.data->>'nom';

-- 3) Parcelles -----------------------------------------------------------------------
drop view if exists public.export_parcelles;
create view public.export_parcelles with (security_invoker = true) as
select
  public.en_nombre(p.data->>'saison')::int              as "Saison",
  f.data->>'nom'                                        as "Fournisseur",
  p.data->>'nom'                                        as "Parcelle",
  p.data->>'type'                                       as "Culture",
  public.en_nombre(p.data->>'ha')                       as "Surface (ha)",
  case p.data->>'statut' when 'andain' then 'À moissonner' when 'presser' then 'À presser'
       when 'barger' then 'À barger' when 'ramasser' then 'À ramasser' else 'Terminé' end as "Statut",
  public.en_nombre(p.data->>'bottes')                   as "Bottes pressées",
  public.en_nombre(p.data->>'bBarg')                    as "Bottes bargées",
  public.en_nombre(p.data->>'bRam')                     as "Bottes ramassées",
  coalesce(public.en_nombre(p.data->>'cBarg'),0) + coalesce(public.en_nombre(p.data->>'cRam'),0) as "Bottes cassées",
  public.en_nombre(p.data->>'t')                        as "Tonnage (t)",
  p.data->>'notes'                                      as "Notes"
from public.parcelles p
left join public.fournisseurs f on f.id = p.data->>'fid'
order by 1 desc, 2, 3;

grant select on public.export_fournisseurs, public.export_achats, public.export_parcelles to authenticated;
