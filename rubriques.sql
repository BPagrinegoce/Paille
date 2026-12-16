-- Rubriques (Saison, Achat de paille, Compost) et droits d'accès par compte.
-- À coller dans Supabase > SQL Editor > New query, puis « Run ».
-- On peut le relancer sans risque.

-- ▼▼▼ REMPLACE TON_EMAIL_ICI PAR L'E-MAIL AVEC LEQUEL TU TE CONNECTES À L'APPLI ▼▼▼
select set_config('bp.admin', 'TON_EMAIL_ICI', false);

do $$ begin
  if current_setting('bp.admin') not like '%@%' then
    raise exception 'Ligne 6 : remplace TON_EMAIL_ICI par ton e-mail de connexion, puis relance.';
  end if;
end $$;

-- 1) Profils : un par compte, avec ses rubriques ---------------------------------
create table if not exists public.profils (
  user_id   uuid primary key references auth.users(id) on delete cascade,
  email     text,
  nom       text,
  admin     boolean not null default false,
  rubriques text[]  not null default '{}'
);

-- un profil est créé tout seul pour chaque nouveau compte (sans rubrique au départ)
create or replace function public.profil_nouveau() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profils (user_id, email) values (new.id, new.email)
  on conflict (user_id) do update set email = excluded.email;
  return new;
end $$;
drop trigger if exists profil_nouveau on auth.users;
create trigger profil_nouveau after insert or update of email on auth.users
  for each row execute function public.profil_nouveau();

-- les comptes qui existent déjà gardent ce qu'ils avaient : Saison + Achat de paille
insert into public.profils (user_id, email, rubriques)
  select id, email, array['saison','paille'] from auth.users
  on conflict (user_id) do nothing;

-- administrateur : toi, avec toutes les rubriques
do $$ begin
  update public.profils set admin = true, rubriques = array['saison','paille','compost']
    where lower(email) = lower(trim(current_setting('bp.admin')));
  if not found then
    raise exception 'Aucun compte avec l''e-mail % : vérifie-le dans Authentication > Users.', current_setting('bp.admin');
  end if;
end $$;

-- 2) Fonctions de contrôle ---------------------------------------------------------
create or replace function public.est_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select admin from public.profils where user_id = auth.uid()), false)
$$;
create or replace function public.a_rubrique(r text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profils
                 where user_id = auth.uid() and (admin or r = any(rubriques)))
$$;

alter table public.profils enable row level security;
drop policy if exists "profil lecture" on public.profils;
create policy "profil lecture" on public.profils for select to authenticated
  using (user_id = auth.uid() or public.est_admin());
drop policy if exists "profil admin" on public.profils;
create policy "profil admin" on public.profils for update to authenticated
  using (public.est_admin()) with check (public.est_admin());
grant select, update on public.profils to authenticated;

-- 3) Tables du compost (même forme que les autres : id + data) ----------------------
create table if not exists public.compost_tiers (
  id text primary key, data jsonb not null default '{}', updated_at timestamptz default now());
create table if not exists public.compost_mvts (
  id text primary key, data jsonb not null default '{}', updated_at timestamptz default now());
grant select, insert, update, delete on public.compost_tiers, public.compost_mvts to authenticated;

do $$ begin
  begin alter publication supabase_realtime add table public.compost_tiers; exception when others then null; end;
  begin alter publication supabase_realtime add table public.compost_mvts;  exception when others then null; end;
end $$;

-- 4) Droits par rubrique ------------------------------------------------------------
-- on retire les anciennes règles (« tout compte connecté voit tout ») et on met les nouvelles
do $$ declare p record; begin
  for p in select policyname, tablename from pg_policies
           where schemaname = 'public'
             and tablename in ('fournisseurs','achats','parcelles','compost_tiers','compost_mvts')
  loop
    execute format('drop policy %I on public.%I', p.policyname, p.tablename);
  end loop;
end $$;

alter table public.fournisseurs  enable row level security;
alter table public.achats        enable row level security;
alter table public.parcelles     enable row level security;
alter table public.compost_tiers enable row level security;
alter table public.compost_mvts  enable row level security;

-- Fournisseurs de paille : lus par Saison et Achat de paille, modifiés par Achat de paille
create policy "lecture" on public.fournisseurs for select to authenticated
  using (public.a_rubrique('paille') or public.a_rubrique('saison'));
create policy "ecriture" on public.fournisseurs for all to authenticated
  using (public.a_rubrique('paille')) with check (public.a_rubrique('paille'));

-- Achats de paille : rubrique Achat de paille
create policy "tout" on public.achats for all to authenticated
  using (public.a_rubrique('paille')) with check (public.a_rubrique('paille'));

-- Parcelles : lues par Saison et Achat de paille (surfaces des fournisseurs), modifiées par Saison
create policy "lecture" on public.parcelles for select to authenticated
  using (public.a_rubrique('paille') or public.a_rubrique('saison'));
create policy "ecriture" on public.parcelles for all to authenticated
  using (public.a_rubrique('saison')) with check (public.a_rubrique('saison'));

-- Compost : rubrique Compost
create policy "tout" on public.compost_tiers for all to authenticated
  using (public.a_rubrique('compost')) with check (public.a_rubrique('compost'));
create policy "tout" on public.compost_mvts for all to authenticated
  using (public.a_rubrique('compost')) with check (public.a_rubrique('compost'));

-- 5) Historique : aussi pour le compost, et chacun ne voit que ses rubriques ----------
do $$ begin
  if to_regclass('public.historique') is not null then
    execute 'drop trigger if exists historique_trg on public.compost_tiers';
    execute 'create trigger historique_trg after insert or update or delete on public.compost_tiers for each row execute function public.log_historique()';
    execute 'drop trigger if exists historique_trg on public.compost_mvts';
    execute 'create trigger historique_trg after insert or update or delete on public.compost_mvts for each row execute function public.log_historique()';
    execute 'drop policy if exists "lecture historique" on public.historique';
    execute $p$create policy "lecture historique" on public.historique for select to authenticated using (
      case table_nom
        when 'achats'    then public.a_rubrique('paille')
        when 'parcelles' then public.a_rubrique('saison') or public.a_rubrique('paille')
        when 'fournisseurs' then public.a_rubrique('saison') or public.a_rubrique('paille')
        else public.a_rubrique('compost') end)$p$;
  end if;
end $$;
