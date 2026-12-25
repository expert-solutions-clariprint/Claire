# ClaireTests

## Lancer toutes les suites

Depuis la racine du dépôt, utiliser un environnement Unix avec Python 3,
une installation complète de Claire (compilateur, en-têtes et bibliothèques),
`libedit` et un compilateur C++ compatible ASan et UBSan (`g++` par défaut,
modifiable via `CXX`).

Pour Claire 3.8.1, préparer les sources C++ et les objets natifs du même
répertoire de travail, puis lancer les huit suites depuis la racine.

```sh
make tmpclaire2
sh tests/check.sh full
```

`full` exécute les suites ci-dessous dans l'ordre et continue après l'échec
d'une suite. Son code de sortie est non nul si une suite échoue. Pour isoler
un échec, relancer `sh tests/check.sh NOM`. La commande historique `all`
reste limitée aux tests de pression mémoire, d'exécution et d'interruptions.
Utiliser `CLAIRE=/chemin/vers/bin/claire sh tests/check.sh full` pour choisir
l'installation utilisée par `all`, `torture` et `differential`. Les autres
suites construisent des exécutables locaux.

| Commande | Ce qui est testé |
|---|---|
| `all` | Pression mémoire, exécution et interruptions avec le binaire installé et le module compilé |
| `torture` | Cycles, exceptions imbriquées et 100 000 opérations reproductibles, en interprété et en compilé |
| `differential` | Comparaison des traces dans les quatre configurations, avec et sans GC forcé |
| `signals` | Neuf contrôles de la file interne des signaux C++ |
| `address` | Pression mémoire et interruptions en mode interprété avec AddressSanitizer |
| `undefined` | Mêmes scénarios avec UndefinedBehaviorSanitizer |
| `full-address` | Distribution et tests compilés avec ASan |
| `full-undefined` | Distribution et tests compilés avec UBSan |

## Fiabilité et reproduction

`tests/ClaireTests/reliability.cl` est chargé avec `CLAIRE_RELIABILITY=1`
par les pilotes concernés. Les tests de signaux évitent ainsi le coût de
chargement de ces scénarios avant `READY`.

- **GC** — Un cycle de deux objets partage une référence avec une liste
  imbriquée. Après deux collectes, puis un retour arrière et une nouvelle
  collecte, le test vérifie les valeurs et l'identité des objets. La racine
  précédente est conservée par le journal des modifications.
- **Exceptions** — Une exception est levée dans le traitement d'une autre.
  Le test vérifie les deux causes, les restaurations successives, la profondeur
  et la réussite d'un nouveau `commit()` après trois répétitions.
- **Backtracking** — Une pile indépendante de douze instantanés sert de
  référence pour les choix, écritures, validations et annulations, y compris
  après exception. Chaque étape contrôle un entier, un flottant, une référence,
  une liste et un tableau. Une collecte explicite intervient toutes les
  1 024 étapes. Les mondes encore ouverts sont ensuite annulés et vérifiés.
- **Comparaison** — `differential.py` compare l'empreinte finale des deux
  parcours longs. Pour `differential`, il compare aussi les 32 lignes
  d'état du même parcours court en interprété et en compilé, avec et sans
  `-gcstress`. Une sortie incomplète ou divergente entraîne un échec.
- **Signaux** — `signals.cpp` remplit la file avec des signaux alternés
  jusqu'à 31, 32, 33 et 128 envois. Il contrôle l'ordre, le marqueur de
  saturation `-1` dans la dernière case et la réutilisation après vidage.

La graine par défaut est 381. Pour reproduire une divergence ou raccourcir
le parcours long, utiliser une graine de 1 à 2 147 483 646 et un nombre
positif d'étapes. Le parcours court conserve toujours 32 étapes.

```sh
CLAIRE_TEST_SEED=381 CLAIRE_TEST_STEPS=100000 sh tests/check.sh torture
CLAIRE_TEST_SEED=381 sh tests/check.sh differential
```

## Instrumentation complète

`sh tests/check.sh sanitizers` enchaîne `full-address` et `full-undefined`.
Chacune nécessite les sources générées par `make tmpclaire2`, les fichiers
de `release/`, `make` et un compilateur compatible avec les options de g++.
`tests/instrument.sh` crée une distribution temporaire par outil. Le pilote
C++ applique le même instrumenteur lors de la compilation et de l'édition de
liens du noyau, de la console, des modules standard, du compilateur Claire et
du C++ généré pour ClaireTests. La distribution système reste inchangée.
Chaque version exécute les tests de pression mémoire, d'interruptions,
de torture et de comparaison. Un diagnostic de l'instrumenteur arrête le
processus concerné.

## Variante avec les objets d'une installation existante

Pour relier `signals`, `address` et `undefined` aux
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
  sh tests/check.sh torture
  sh tests/check.sh differential
  sh tests/check.sh sanitizers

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
sortie. Les modes `address` et `undefined` instrumentent uniquement `Kernel.cpp`.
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
