# ClaireTests

Depuis la racine du dépôt, sélectionner le binaire installé à tester.
Par défaut le script utilise le premier `claire` du PATH.

```sh
CLAIRE=/chemin/vers/bin/claire sh tests/check.sh all
sh tests/check.sh interrupts
```

Le script copie les sources dans un répertoire temporaire, exécute
`claire -cm` dans le dossier ClaireTests et lance les mêmes scénarios
en mode interprété puis compilé, avec et sans `-gcstress`.
Il faut Python 3, un environnement Unix et une installation de Claire
avec son compilateur, ses en-têtes et ses bibliothèques.

Pour exécuter uniquement les tests sans signaux externes dans Claire :

```sh
cd tests/ClaireTests
claire -f init.cl -eval 'load(ClaireTests)' -eval 'ClaireTests/run_all()' -q
```

Les assertions sont dans le module. Ajouter les nouveaux fichiers à
`made_of` dans `init.cl` et leurs appels dans `suite.cl`. Le test de boucle
effectue 200 000 itérations en mode normal et 2 000 sous GC forcé.
Le pilote Python isole chaque scénario, envoie les signaux après READY
et vérifie les délais et le marqueur PASS. Un échec entraîne un code
de sortie non nul.

Après `make tmpclaire2`, les commandes complémentaires
`sh tests/check.sh signals`, `sh tests/check.sh address` et
`sh tests/check.sh undefined` testent respectivement la file interne
C++ et le module interprété avec le noyau instrumenté par ASan ou UBSan.
Sous `-gcstress`, ces deux noyaux instrumentés disposent de 60 secondes
pour atteindre `READY`, contre 15 secondes habituellement. Le délai de
réponse à chaque signal reste de 0,8 seconde.

## Protection des listes temporaires

`test_temporary_lists()` compare directement le résultat de `explode` à
une liste littérale dans les deux sens. La suite appelle cette méthode
depuis `run_all()`. Le passage compilé sous `-gcstress` vérifie que les
deux listes restent accessibles pendant l’évaluation de la comparaison.

## Pression mémoire

`sh tests/check.sh pressure` exécute les scénarios dans des processus séparés.
Les deux tests des primitives de protection GC exigent le module compilé. La commande `all` les inclut aussi.
Utiliser une distribution reconstruite avec la cause de collecte dans
la trace `-logo`.

Tous les scénarios utilisent `-s 0 0` sans `-gcstress`.

| Scénario | Charge | Vérification |
|---|---|---|
| short | 150 000 petits objets éphémères | Collectes Object et contenu des 20 survivants |
| pressure | 5 000 listes de taille variable | Collectes Chunk, contenu des listes conservées et restauration par backtracking |
| world | Un monde et 9 998 mises à jour | Erreur 37 sur choice et store, restauration et réutilisation |
| growth | 25 000 mises à jour avec `-auto` | Deux agrandissements, commit imbriqué et restauration des entiers, références et flottants |
| eval-stack | Deux appels avec un cadre de 7 900 cases | Erreur 24 à chaque essai et nouvel appel réussi |
| gc-stack | 21 000 protections puis réservation de 21 000 places | Erreur 27 et réutilisation de 19 000 places |
| gc-growth | Réservation unique de 45 000 places avec `-auto` | Capacité de 20 000 à 80 000 et nouvelle utilisation |

Le test d’évaluation utilise une lambda dont la dimension varie pour solliciter
la pile Claire indépendamment de la profondeur de récursion native. Le noyau
réserve 100 cases sur 8 000 au traitement des erreurs. Pour la pile GC,
`stacks.cl` appelle les primitives via `externC` en répétant la même racine
pour isoler la capacité de protection du volume de mémoire alloué.
Après la reprise, une collecte explicite vérifie la survie d'une liste.

Claire coupe les traces sur un tube. Le pilote utilise donc un pseudo-terminal
et exige au moins deux collectes terminées de la cause ciblée entre les
marqueurs BEGIN et END. Le nombre exact varie selon la plateforme.
La pile des mondes a sa propre limite et sa croissance ne compte pas comme GC.
