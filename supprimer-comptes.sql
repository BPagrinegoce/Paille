-- Suppression d'un compte depuis l'écran « Comptes » de l'appli.
-- À coller dans Supabase > SQL Editor > New query, puis « Run ». On peut le relancer sans risque.
-- Ne contient aucune donnée : ce fichier peut rester public sur GitHub.
-- Seul un administrateur peut supprimer, et personne ne peut supprimer son propre compte.
create or replace function public.supprimer_compte(cible uuid) returns void
language plpgsql security definer set search_path = public, auth as $$
begin
  if not public.est_admin() then
    raise exception 'Seul un administrateur peut supprimer un compte.';
  end if;
  if cible = auth.uid() then
    raise exception 'Tu ne peux pas supprimer ton propre compte.';
  end if;
  delete from auth.users where id = cible;   -- le profil part avec (on delete cascade)
end $$;
revoke all on function public.supprimer_compte(uuid) from public, anon;
grant execute on function public.supprimer_compte(uuid) to authenticated;
