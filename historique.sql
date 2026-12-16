-- Historique des parcelles : qui a changé quoi, et quand.
-- À coller une seule fois dans Supabase > SQL Editor > New query, puis « Run ».
-- Ne contient aucune donnée : ce fichier peut rester public sur GitHub.

create table if not exists public.parcelles_historique (
  id          bigint generated always as identity primary key,
  parcelle_id text        not null,
  action      text        not null,           -- 'ajout', 'modif' ou 'suppression'
  avant       jsonb,
  apres       jsonb,
  user_id     uuid,
  user_email  text,
  fait_le     timestamptz not null default now()
);
create index if not exists parcelles_historique_pid on public.parcelles_historique (parcelle_id, fait_le desc);

-- Chaque ajout / modification / suppression d'une parcelle écrit une ligne,
-- avec le compte connecté qui l'a faite. Personne ne peut tricher depuis l'appli :
-- c'est la base elle-même qui écrit l'historique.
create or replace function public.parcelles_log() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.data is not distinct from old.data then
    return new;                                  -- rien n'a changé
  end if;
  insert into public.parcelles_historique (parcelle_id, action, avant, apres, user_id, user_email)
  values (
    coalesce(new.id, old.id)::text,
    case tg_op when 'INSERT' then 'ajout' when 'UPDATE' then 'modif' else 'suppression' end,
    case when tg_op in ('UPDATE','DELETE') then old.data end,
    case when tg_op in ('INSERT','UPDATE') then new.data end,
    auth.uid(),
    auth.jwt() ->> 'email'
  );
  return coalesce(new, old);
end $$;

drop trigger if exists parcelles_historique_trg on public.parcelles;
create trigger parcelles_historique_trg
  after insert or update or delete on public.parcelles
  for each row execute function public.parcelles_log();

-- Lecture seule pour les comptes connectés ; personne ne peut modifier ou effacer l'historique.
alter table public.parcelles_historique enable row level security;
drop policy if exists "lecture historique" on public.parcelles_historique;
create policy "lecture historique" on public.parcelles_historique
  for select to authenticated using (true);
revoke insert, update, delete on public.parcelles_historique from anon, authenticated;
grant select on public.parcelles_historique to authenticated;
