-- Historique des parcelles, fournisseurs et achats : qui a changé quoi, et quand.
-- À coller dans Supabase > SQL Editor > New query, puis « Run ».
-- On peut le relancer sans risque : il ne perd rien de ce qui est déjà enregistré.
-- Ne contient aucune donnée : ce fichier peut rester public sur GitHub.

create table if not exists public.historique (
  id          bigint generated always as identity primary key,
  table_nom   text        not null,           -- 'parcelles', 'fournisseurs' ou 'achats'
  ref_id      text        not null,           -- id de la ligne modifiée
  action      text        not null,           -- 'ajout', 'modif' ou 'suppression'
  avant       jsonb,
  apres       jsonb,
  user_id     uuid,
  user_email  text,
  fait_le     timestamptz not null default now()
);
create index if not exists historique_ref on public.historique (table_nom, ref_id, fait_le desc);

-- Reprend l'historique des parcelles de la première version, s'il existe.
do $$ begin
  if to_regclass('public.parcelles_historique') is not null then
    insert into public.historique (table_nom, ref_id, action, avant, apres, user_id, user_email, fait_le)
      select 'parcelles', parcelle_id, action, avant, apres, user_id, user_email, fait_le
      from public.parcelles_historique;
    drop table public.parcelles_historique;
  end if;
end $$;
drop trigger if exists parcelles_historique_trg on public.parcelles;
drop function if exists public.parcelles_log();

-- Chaque ajout / modification / suppression écrit une ligne, avec le compte connecté
-- qui l'a faite. C'est la base elle-même qui écrit : personne ne peut tricher depuis l'appli.
create or replace function public.log_historique() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.data is not distinct from old.data then
    return new;                                  -- rien n'a changé
  end if;
  insert into public.historique (table_nom, ref_id, action, avant, apres, user_id, user_email)
  values (
    tg_table_name,
    case when tg_op = 'DELETE' then old.id else new.id end::text,
    case tg_op when 'INSERT' then 'ajout' when 'UPDATE' then 'modif' else 'suppression' end,
    case when tg_op in ('UPDATE','DELETE') then old.data end,
    case when tg_op in ('INSERT','UPDATE') then new.data end,
    auth.uid(),
    auth.jwt() ->> 'email'
  );
  return case when tg_op = 'DELETE' then old else new end;
end $$;

drop trigger if exists historique_trg on public.parcelles;
create trigger historique_trg after insert or update or delete on public.parcelles
  for each row execute function public.log_historique();
drop trigger if exists historique_trg on public.fournisseurs;
create trigger historique_trg after insert or update or delete on public.fournisseurs
  for each row execute function public.log_historique();
drop trigger if exists historique_trg on public.achats;
create trigger historique_trg after insert or update or delete on public.achats
  for each row execute function public.log_historique();

-- Lecture seule pour les comptes connectés ; personne ne peut modifier ou effacer l'historique.
alter table public.historique enable row level security;
drop policy if exists "lecture historique" on public.historique;
create policy "lecture historique" on public.historique
  for select to authenticated using (true);
revoke insert, update, delete on public.historique from anon, authenticated;
grant select on public.historique to authenticated;
