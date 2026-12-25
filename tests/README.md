# ClaireTests

## Lancer les quatre suites avec Claire installé

Depuis la racine du dépôt, utiliser un environnement Unix avec Python 3,
une installation complète de Claire (compilateur, en-têtes et bibliothèques),
`libedit` et un compilateur C++ compatible ASan et UBSan (`g++` par défaut,
modifiable via `CXX`).

**La commande `all` ne lance pas les trois suites complémentaires.**

| Commande | Ce qui est testé |
|---|---|
| `all` | Pression mémoire, exécution et interruptions avec le binaire installé et le module compilé |
| `signals` | File interne des signaux C++ |
| `address` | Pression mémoire et interruptions en mode interprété avec AddressSanitizer |
| `undefined` | Mêmes scénarios avec UndefinedBehaviorSanitizer |

Seule la première de ces quatre commandes utilise `CLAIRE` directement.
Les trois autres construisent leurs propres exécutables. Pour les relier aux
bibliothèques installées, utiliser les sources du dépôt correspondant à la
version installée et à son architecture. Il faut aussi l’objet d’initialisation
`sclaire-s.o` du répertoire de compilation de la distribution. Si ce répertoire
n’est plus disponible, exécuter `make tmpclaire2` dans le dépôt correspondant
pour générer l’objet équivalent `csrc/claire-s.o`.

Le bloc suivant sélectionne le premier `claire` du `PATH` par défaut.
Pour choisir une autre installation, définir au préalable
`export CLAIRE=/chemin/vers/bin/claire`. Pour réutiliser l’objet de la
distribution, définir `export CLAIRE_INIT_OBJ=/chemin/vers/sclaire-s.o`.

```sh
(
  set -eu
  CLAIRE=${CLAIRE:-$(command -v claire)}
  export CLAIRE
  prefix=$(python3 -c 'import pathlib, sys; print(pathlib.Path(sys.argv[1]).resolve().parents[1])' "$CLAIRE")
  echo "Installation : $prefix"
  "$CLAIRE" -eval 'printf("Claire ~A\n",release())' -q

  sh tests/check.sh all

  # Isoler les objets installés de ceux d’une autre compilation du dépôt.
  work=$(mktemp -d "/tmp/ClaireTests.XXXXXX")
  trap 'rm -rf "$work"' EXIT
  mkdir "$work/kernel" "$work/console" "$work/csrc"
  cp -R tests "$work/"
  cp kernel/Kernel.cpp "$work/kernel/"
  cp console/clConsole.cpp "$work/console/"
  ln -s "$prefix/include" "$work/include"
  ln -s "$prefix/lib/Console.o" "$work/console/clConsole.o"
  for module in Core Generate Language Optimize Reader Serialize; do
    ln -s "$prefix/lib/$module.o" "$work/csrc/"
  done
  cp "${CLAIRE_INIT_OBJ:-csrc/claire-s.o}" "$work/csrc/claire-s.o"

  cd "$work"
  sh tests/check.sh signals
  sh tests/check.sh address
  sh tests/check.sh undefined
)
```

Le bloc s’arrête au premier échec et supprime le répertoire temporaire à la
sortie. Seul `Kernel.cpp` est instrumenté dans les suites ASan et UBSan.
Sous `-gcstress`, ces deux noyaux instrumentés disposent de 60 secondes
pour atteindre `READY`, contre 15 secondes habituellement. Le délai de
réponse à chaque signal reste de 0,8 seconde.

## Exécuter une partie de la suite

```sh
sh tests/check.sh interrupts
sh tests/check.sh pressure
```

Ces deux commandes utilisent aussi `CLAIRE`. Le script copie les sources dans
un répertoire temporaire et exécute `claire -cm` dans le dossier ClaireTests.
Les interruptions sont testées en mode interprété puis compilé, avec et sans
`-gcstress`. Les tests de pression mémoire s’exécutent sans `-gcstress`.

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
