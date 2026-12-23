# Appli « Achats de paille » – version hébergée gratuite

L'appli tourne sur deux services gratuits :

- **Supabase** stocke les données et gère les comptes de connexion.
- **GitHub Pages** héberge la page web.

Compte environ 20 minutes pour tout mettre en place, la première fois seulement.

## Contenu du dossier

| Fichier | Rôle |
|---|---|
| `index.html` | l'appli |
| `config.js` | les 2 codes de ta base Supabase (à remplir, étape 2) |
| (pas dans le dépôt) `supabase.sql` | fichier gardé hors de GitHub : il contient tes contacts fournisseurs, il ne doit pas être public |
| `historique.sql` | active l'historique des parcelles, fournisseurs et achats (qui a changé quoi) : à coller une fois dans Supabase > SQL Editor |
| `rubriques.sql` | rubriques Saison / Achat de paille / Compost, droits par compte et tables du compost : à coller une fois dans Supabase > SQL Editor, après avoir mis ton e-mail ligne 6 |
| `communes.json`, `departements.json` | noms des villes et contours des départements |
| `manifest.json`, `icon.png` | icône pour l'écran d'accueil du téléphone |
| `.github/workflows/reveil-supabase.yml` | empêche la base gratuite de se mettre en pause |

## Étape 1 – Créer la base Supabase

1. Va sur **supabase.com**, puis **Start your project**, et crée un compte gratuit (avec GitHub ou un e-mail).
2. Clique sur **New project** :
   - Name : `paille`
   - Database password : invente un mot de passe et garde-le de côté.
   - Region : **West EU (Paris)**.
   - Plan : **Free**.
3. Quand le projet est prêt, ouvre **SQL Editor** dans le menu de gauche, puis **New query**. Colle tout le contenu du fichier `supabase.sql` et clique sur **Run**. Le message « Success » doit s'afficher.
4. Va dans **Authentication > Sign In / Providers** et **désactive « Allow new users to sign up »**. Comme ça, personne ne peut se créer de compte tout seul.
5. Va dans **Authentication > Users > Add user > Create new user** :
   - mets ton e-mail et un mot de passe ;
   - coche **Auto Confirm User**.

   Refais la même chose pour chaque chauffeur.

## Étape 2 – Récupérer les 2 codes

Dans Supabase, va dans **Project Settings > Data API**, ou **API** selon la version. Copie :

- **Project URL** : elle ressemble à `https://abcd1234.supabase.co`.
- la clé **anon public** : une longue suite de caractères.

Ouvre `config.js` avec le Bloc-notes et colle ces deux valeurs à la place de `COLLE_ICI_…`, en gardant les guillemets.

> La clé « anon public » est faite pour être visible dans une page web. Tes données restent protégées : la base n'accepte que les personnes connectées avec un compte que tu as créé à l'étape 1.
> Ne mets **jamais** la clé « service_role » dans ce fichier.

## Étape 3 – Mettre l'appli en ligne avec GitHub Pages

1. Crée un compte gratuit sur **github.com**.
2. Clique sur **+ > New repository** :
   - Nom : `paille`
   - Choisis **Public**. C'est obligatoire pour que GitHub Pages soit gratuit. Le code sera visible, mais pas tes données.
   - Clique sur **Create repository**.
3. Clique sur **uploading an existing file** et glisse **tout le contenu du dossier**, y compris le dossier `.github`. Clique ensuite sur **Commit changes**.
   - Si le dossier `.github` ne passe pas en glisser-déposer, ce n'est pas grave. Seul le réveil automatique de la base ne marchera pas (voir plus bas).
4. Va dans **Settings > Pages**. Dans « Branch », choisis **main** et **/ (root)**, puis clique sur **Save**.
5. Une ou deux minutes plus tard, ton appli est en ligne à l'adresse **https://TON-PSEUDO.github.io/paille/**.

## Étape 4 – Sur le téléphone

1. Ouvre l'adresse dans Safari (iPhone) ou Chrome (Android) et connecte-toi.
2. Ajoute l'appli à l'écran d'accueil :
   - sur iPhone : **Partager > Sur l'écran d'accueil** ;
   - sur Android : **⋮ > Ajouter à l'écran d'accueil**.
3. Sur la carte, appuie sur **📍 Ma position** et accepte la localisation. Le point bleu, c'est toi.

## Ce qui change par rapport à la version Claude

- **Ta position** : un bouton 📍 sur la carte des fournisseurs et sur celle des parcelles.
- **Photos aériennes IGN** : elles couvrent toute la France, directement depuis l'IGN.
- **Détection des parcelles (RPG)** : elle marche partout en France, plus seulement dans la zone Eure / Eure-et-Loir.
- **Placement automatique** : un fournisseur est placé sur la carte grâce à la Base Adresse Nationale.
- **Export Excel** : il se télécharge directement.
- **Connexion** : chacun se connecte avec son e-mail et son mot de passe. Les modifications apparaissent en direct chez tout le monde.

## Bon à savoir sur la gratuité

- **Pause de la base** : sur l'offre gratuite, Supabase **met en pause une base qui n'a reçu aucune requête pendant une semaine**. Le fichier `.github/workflows/reveil-supabase.yml` l'interroge 2 fois par semaine pour l'éviter.
  - Vérifie une fois dans l'onglet **Actions** de ton dépôt GitHub que le réveil est activé. Clique sur **Garder la base éveillée**, puis sur **Run workflow** pour tester.
  - Si la base se met quand même en pause, Supabase t'envoie un e-mail avant. Tu la relances depuis le tableau de bord Supabase avec **Restore project**, gratuitement, et rien n'est perdu.
- **Limites de l'offre gratuite** : 500 Mo de base, ce qui est très largement suffisant pour ton usage, et 2 projets maximum.

## Modifier l'appli plus tard

- **Le plus simple** : donne à Claude l'accès à ton dépôt GitHub `paille`. Claude modifie le code directement, et le site se met à jour tout seul en une minute.
- **Sinon** : remplace `index.html` dans GitHub avec **Add file > Upload files**.

## Supprimer un compte
Pour que le bouton « Supprimer » de l’écran Comptes marche, colle une fois le fichier `supprimer-comptes.sql` dans Supabase > SQL Editor > New query, puis « Run ».

## Exporter des tableaux lisibles
Colle une fois `vues-lisibles.sql` dans Supabase > SQL Editor > Run. Ensuite Table Editor > export_fournisseurs / export_achats / export_parcelles > Export > Export to CSV.

## Notifications des relances à 8 h
1. Supabase > SQL Editor > New query : colle `push.sql`, puis « Run ».
2. Supabase > Project Settings > API Keys : copie la clé **secrète** (`sb_secret_…`, ou l'ancienne « service_role »).
   GitHub > ce dépôt > Settings > Secrets and variables > Actions > New repository secret :
   nom `SUPABASE_SERVICE_ROLE_KEY`, valeur = la clé copiée. Ne la colle jamais ailleurs (ni dans un fichier, ni dans un message).
3. GitHub > Actions > « Relances du matin » > Run workflow (mode `test`) : crée les clés de notification.
4. Sur l'iPhone : ouvre l'appli depuis son icône sur l'écran d'accueil > Tableau de bord > « Activer les relances à 8 h ».
5. Relance l'action en mode `test` : une notification d'essai arrive tout de suite.
Ensuite c'est automatique, chaque matin à 8 h (heure de Paris), seulement s'il y a des relances du jour ou en retard.

## Rubrique Transport (livraisons des chauffeurs, CMR)
1. Supabase > SQL Editor > New query : colle `transport.sql`, puis « Run » (crée la table des livraisons et le dossier privé des CMR).
2. Écran Comptes : coche « Transport » pour chaque chauffeur (et seulement Transport s'il n'a besoin de rien d'autre).
3. Le chauffeur ouvre l'appli : il arrive directement sur ses livraisons.

## Envoi du travail aux chauffeurs (onglet Transport > Attribution)
Une seule fois : Supabase > **Edge Functions** > **Deploy a new function** > **Via Editor**.
Nom de la fonction : `notifier`. Remplace tout le code par le contenu de `supabase/functions/notifier/index.ts`, puis **Deploy function**.
Laisse « Verify JWT » activé. Aucune clé à copier : Supabase les fournit lui-même à la fonction.
Chaque chauffeur active ensuite les notifications sur son téléphone (bouton « Activer les notifications » dans Transport).

## Optimisation des transports (onglet Transport > Optimisation, admins seulement)
1. Supabase > SQL Editor > New query : colle `transport-optimisation.sql`, puis « Run ».
2. Ajoute tes lieux de départ, puis tes transports. L'appli choisit le départ qui fait le moins de km et propose les camions à enchaîner.
Les km viennent du calcul d'itinéraire gratuit de l'IGN (trajet voiture) : pour un pont bas ou une limite de tonnage, utilise le bouton Itinéraire de la livraison.

## Rubrique Vente (clients, ventes, achat-revente)
1. Supabase > SQL Editor > New query : colle `vente.sql`, puis « Run ».
2. Écran Comptes : coche « Vente » pour chaque personne qui doit y accéder (les admins la voient déjà).

## Rubrique Facturation
1. Supabase > SQL Editor > New query : colle `facturation.sql`, puis « Run » (après `vente.sql`).
2. Appli > Facturation > Réglages : remplis les coordonnées de l'entreprise.
Une facture validée ne peut plus être modifiée ni supprimée : la base le refuse. Pour corriger, fais un avoir.
Factures d'achat (autofacturation) : faites à la place du fournisseur, avec une suite de numéros par fournisseur. Faire signer le mandat avant la première.
