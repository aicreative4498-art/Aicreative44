# Manuel administrateur

## Mise en place, dans cet ordre

1. **Paramètres** : coordonnées du groupe, tarifs de livraison par ville, modes de paiement, taux de TVA, classes tarifaires.
2. **Filiales → SIOURI CERAM** : raison sociale, ICE, IF, RC, adresse, RIB. Sans ces informations, aucune facture ne peut être émise.
3. **Succursales** et **Dépôts** : renommez les fiches de départ ou ajoutez les vôtres. Le code de la succursale figure dans les numéros de pièces : ne le changez plus après la première commande.
4. **Paramètres → Numérotation** : préfixe et nombre de chiffres par type de pièce. À fixer avec votre comptable avant la première facture.
5. **Utilisateurs et droits** : invitez les employés. Prévoyez deux super administrateurs.
6. **Catégories, Marques, Produits**, puis stock initial par une commande fournisseur et sa réception.

## Ajouter une filiale

Créez la filiale, puis sa succursale, puis son dépôt. Revenez sur la filiale et choisissez la succursale qui traite ses commandes en ligne : sans ce choix, ses produits s'affichent en rupture sur le site.

## Produits

- Prix saisis HT ou TTC, au choix. Le site affiche toujours le TTC.
- Une déclinaison par taille, couleur ou modèle, avec sa référence et son prix.
- Un produit reste invisible tant que « Visible sur le site » n'est pas coché.
- Images : JPEG, PNG ou WebP, 4 Mo maximum par envoi.

## Conditions commerciales

Sur la fiche client : classe tarifaire, remise personnelle, délai de paiement, plafond de crédit, prix négociés. Le client paie le prix le plus bas entre la promotion et sa remise. Un prix négocié remplace tout le reste.

## Droits

Le tableau « Droits par rôle » montre ce que chaque rôle peut faire. Seul un super administrateur peut le modifier. Pour un départ : **Désactiver** coupe l'accès immédiatement et conserve l'historique.

## Contrôles

- **Journal d'audit** : qui a modifié quoi, avec l'ancienne et la nouvelle valeur.
- **Stock** : une bannière rouge signale un écart entre le stock et le journal des mouvements. Elle ne doit jamais apparaître.
- **Paramètres → Services externes** : indique ce qui est réellement actif (carte, e-mails, SMS).

## Rapports

Ventes, produits, stock, clients, fournisseurs, paiements, succursales. Export Excel (CSV) et PDF. Une vente compte à la date de confirmation de la commande.
