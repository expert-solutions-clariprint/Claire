# Audit du code Claire / XL Claire

- **Date :** 2026-12-18
- **Base auditée :** branche `master`, commit `86e2e2d` (merge PR #3, `configure.in` uniquement depuis `4b477e2`)
- **Mise à jour post-remédiation :** 2026-12-22, branche `claire-3.8` (voir §10)
- **Périmètre :** noyau C++ (`kernel/Kernel.cpp`, `include/*.h`), sources Claire du runtime et du compilateur (`meta/*.cl`, `compile/*.cl`), code généré (`csrc/`), build et hygiène du dépôt.
- **Méthode :** revue statique + tests ciblés avec le binaire précompilé `./tmpclaire2` présent dans le dépôt.
- **Limites :** pas de fuzzing exhaustif ni de campagne ASan/UBSan complète ; les modules applicatifs externes (WebClaire, DB, PDF, etc.) ne sont pas dans ce dépôt.

> **Mise à jour :** les findings P0/P1 sont traités et validés (macOS arm64 + Linux x86_64) ; les points P2 structurels sont traités ou explicitement assumés. Voir le suivi détaillé au §10.

> **Remarque préalable (état historique au 2026-12-18) :** les fichiers `kernel/clAlloc.cpp`, `kernel/clEnv.cpp`, `kernel/clBag.cpp`, `kernel/clPort.cpp`, `kernel/clReflect.cpp`, `kernel/clString.cpp`, `kernel/clSystem.cpp` n'étaient **pas** compilés par `tmpclaire.mk` (qui ne compile que `kernel/Kernel.o`). Ces copies obsolètes, ainsi que leurs équivalents dans `stable2/csrc/`, ont depuis été supprimées (commit `19a58bb`). La source réellement compilée reste le monolithe `kernel/Kernel.cpp`.

---

## 1. Synthèse exécutive

L’architecture (OID compacts, mark & sweep à zones « short »/« chunk », ports extensibles, compilateur vers C++) est intéressante et adaptée à l’objectif branch & bound. En revanche, la **robustesse mémoire est insuffisante pour un usage de production soutenu** :

- plusieurs défauts **critiques** touchent directement le ramasse-miettes, l’allocateur et le code généré ;
- deux bugs critiques sont reproduits directement avec `./tmpclaire2` ;
- de nombreux buffers fixes (`sprintf`, `strcat`, `strcpy`) exposent à des débordements mémoire ;
- la sérialisation 64 bits et certains chemins d’E/S sont incorrects ou dangereux ;
- le compilateur produit dans certains cas du C++ invalide ou silencieusement faux ;
- le build et le dépôt souffrent de duplication de sources et d’absence de tests automatisés.

**Priorité globale : P0 sur le GC, `kill!`, la table des symboles et les débordements de buffers avant toute nouvelle fonctionnalité.**

---

## 2. Reproductions vérifiées

### 2.1 Débordement de la pile de protection GC

```bash
./tmpclaire2 -gcstress -eval 'for i in (1 .. 1000) (let l := list(i, i + 1) in l[1])' -q
# system_error:27 Internal garbage protection stack overflow (160000)

./tmpclaire2 -s 0 0 -eval 'let r := 0 in (for i in (1 .. 20000) r := r + i, printf("~A\n", r))' -q
# system_error:27 Internal garbage protection stack overflow (20000)
```

### 2.2 `kill!` sur tableau → SIGSEGV

```bash
./tmpclaire2 -eval '(let a := make_array(10, integer, 0) in (kill!(a), printf("ok\n")))' -q
# exit 139 (SIGSEGV)
```

### 2.3 Autres anomalies reproduites

```bash
./tmpclaire2 -eval 'printf("~S\n", substring("hello", 4, 2))' -q
# system_error:1 Dynamic allocation, item is too big

./tmpclaire2 -eval 'printf("~S\n", explode("abc", ""))' -q
# system_error:2 Dynamic allocation, too large for available memory
```

---

## 3. Findings critiques — noyau et mémoire

### 3.1 Débordement de la pile de protection GC (`gcStack`)

**Fichiers :** `kernel/Kernel.cpp:2220-2267`, `2391-2404`, `2415-2537` (surtout `2509-2510`).

`ClaireAllocation::mark()` utilise `GC_ANY(...)` pour mettre les références de slots `_object`/`_any` sur `gcStack`. Or `gc()` ne restaure jamais `ClAlloc->index` à la fin du GC. Chaque GC fait donc croître définitivement `gcStack`, et `markStack()` parcourt une liste qui grandit pendant le marquage.

Défauts associés :

- `markStack()` commence à `i = 0` alors que `gcStack[0]` n’est jamais initialisé (`index = 1` dans `init()`) → lecture de mémoire non initialisée ;
- si `maxGC` est atteint pendant le GC, `gc_error()` fait un `longjmp` hors du GC : `inside_gc` reste incrémenté et le tas reste à moitié marqué ;
- `ERROR_FREE` (`include/claire.h:866`) ne restaure pas `ClAlloc->index` : chaque `try`/`Handle` normal fuit un slot GC ;
- `use_as_output_port()` (`5130-5138`) fait `GC_PUSH` sans pop associé ;
- `instantiate()`, `addSlot()`, `make_table_type()` font aussi des `GC_PUSH` non bornés.

**Correction recommandée :** worklist locale au GC (ou sauvegarde/restauration de `index` autour de `gc()`), initialisation/parcours de `gcStack` depuis 1, guard RAII pour `inside_gc`, suppression des `GC_PUSH` non appairés.

### 3.2 `kill!` / `ClaireAllocation::kill()` : décalage d’un cran et corruption de la table des symboles

**Fichier :** `kernel/Kernel.cpp:2597-2631`.

`i = ADR(n)` désigne la charge utile de l’objet, alors que `freeObject()` et `freeChunk()` attendent l’index de l’en-tête (une cellule avant). Conséquences :

- **tableaux** : `freeChunk(i)` (`2621`) lit `a[1]` (le pointeur `isa`) comme taille de chunk → segfault ;
- objets « chunk » : `i < maxList` (`2628`) compare un index absolu à une taille relative → jamais libéré ;
- objets courts : `freeObject(i)` teste le premier champ de l’objet au lieu de l’en-tête → no-op ;
- chaînes : le conteneur `ClaireImport` n’est pas libéré (`freeObject(i)` commenté) ;
- **symboles** : `ClRes->sTable[s->module_I->hash(s->name)] = NULL` (`2624`) ne tient pas compte du sondage linéaire : peut effacer un autre symbole ou laisser un pointeur fantôme dans la table.

`kill!` est exposé à Claire (`meta/function.cl:229`). **Correction :** utiliser l’index d’en-tête (`ADR(n) - 1` pour les OID d’objets/tableaux/imports), corriger la suppression dans la table ouverte (backward-shift/tombstones/rehash), libérer le wrapper des chaînes.

### 3.3 `memset` incomplet de la table des symboles sur 64 bits

**Fichier :** `kernel/Kernel.cpp:1568`.

```c
memset(ClRes->sTable, 0, 4 * (maxHash + 1));
```

`symbol*` fait 8 octets sur LP64 : seule la moitié du tableau est initialisée. Cela fonctionne tant que `malloc` renvoie des pages neuves à zéro, mais devient une corruption aléatoire dès que la mémoire est réutilisée. De plus, les boucles de sondage `module::lookup` (`7410-7418`), `symbol::make` (`7500-7515`) et `integer_I_symbol` (`7585-7590`) lisent `sTable[i]` avant de vérifier `i < maxHash`.

**Correction :** `memset(ClRes->sTable, 0, sizeof(symbol*) * (maxHash + 1))` (ou `calloc`), et borner toutes les boucles par `i < maxHash`.

### 3.4 Freeables : double marquage, callbacks pendant le sweep et exceptions

**Fichiers :** `kernel/Kernel.cpp:2277-2349`, `2220-2267`, `4539-4575`.

- `markFreeableContainer()` appelle `mark(n)` sur **tous** les freeables, y compris ceux déjà marqués par le graphe d’un autre freeable. Or `mark()` ne vérifie pas `SIZE(n) > 0` : il re-bascule le marqueur, ce qui peut laisser un objet non marqué ou faussement marqué.
- `sweepFreeable()` appelle `prefree!`/`free!` (code Claire arbitraire) **pendant** le sweep, avec `inside_gc == 1`, un pointeur `ct = l->content` mis en cache et `l->length` non encore compacté. Si le callback alloue, déclenche un GC imbriqué, modifie `instances` ou lève une exception (`longjmp`), l’état du GC devient incohérent.
- `gc()` fait `inside_gc++` **avant** le test `statusGC == 2` : tout `Cerror` à ce moment laisse `inside_gc` corrompu.
- `kernel_pop_signal()` met `avoid_signal_handling = 1` et bloque les signaux ; si le handler Claire lève une exception, `longjmp` saute la restauration → plus aucun signal n’est traité.

**Correction :** tester `statusGC` avant d’incrémenter `inside_gc`, ne marquer que les freeables non marqués, différer les callbacks hors de la phase de sweep (ou interdire allocation/GC pendant ceux-ci), copier la liste des OID à libérer avant compaction, garantir la restauration de l’état par un guard.

### 3.5 E/S descriptor : boucle `EINTR` qui fait reculer `r`

**Fichier :** `meta/port.cl:1274-1295`.

Dans `read_port` et `write_port` sur `descriptor` :

```claire
if (n = -1 & errno != EINTR) Cerrorno(...)
else r :+ n
```

Si `n == -1` avec `errno == EINTR`, le `else` exécute `r :+ -1` : `r` devient négatif. Au tour suivant, `read/write(fd, buf + r, len - r)` lit/écrit **avant le début du buffer** et sur `len + 1` octets, puis l’erreur s’aggrave à chaque signal. C’est un débordement mémoire exploitable via une interruption de signal.

**Correction :** traiter explicitement `n == -1 && errno == EINTR` en réessayant sans modifier `r` ; idem pour `write`.

### 3.6 Sérialisation : entiers 64 bits corrompus et désérialisation non fiable

**Fichier :** `meta/serialization.cl`.

- `puti` (`55-60`) : `unsigned CL_INT self = (unsigned int)aint` tronque les entiers 64 bits, et `0xFF << offset` est un décalage UB pour `offset >= 32` (int 32 bits). Les entiers hors 32 bits ne font pas un aller-retour correct.
- `bunint` (`309-313`) : décalage signé/implémentation-dépendant.
- `ibserialize(float)` (`255-260`) : `static char buf[256]; sprintf(buf,"%.20f",self)` → débordement pour les grands flottants et perte de précision pour les très petits.
- `bunstring` (`342-353`), `bunblob`/`bunclob` (`514-531`) : tailles lues dans le flux sans borne → DoS mémoire/boucle.
- `bunobject` (`401-419`) instancie une classe arbitraire issue du flux et remplit ses slots ; `bunvar` (`471-487`) peut écraser des variables globales après simple contrôle de type.
- `TMP` (`307`) est un port global partagé, non réentrant.

**Correction :** sérialiser avec des types non signés 64 bits et un buffer dimensionné, borner toutes les tailles, refuser les classes/variables non autorisées, et documenter/valider que `unserialize` n’accepte que des flux de confiance.

### 3.7 Compilateur : `stat_construct` émet `GC_ANY` sans `GC_BIND`/`GC_UNBIND`

**Fichier :** `compile/copt.cl:532-554` (surtout `:541`).

Le `if true` force `GC_ANY(...)` mais `OPT.protection` n’est jamais mis à `true` dans ce cas. `print_body` n’émet `GC_BIND`/`GC_UNBIND` que si `OPT.protection` est vrai (`compile/gsystem.cl:529-531`).

Exemple vérifié : `list(1,...,15)` génère :

```cpp
GC_ANY(l = list::empty(Kernel.emptySet));
```

dans une fonction **sans** `GC_BIND`/`GC_UNBIND` → un slot GC fuit à chaque appel, jusqu’à `system_error:27`.

**Correction :** mettre `OPT.protection := true` dès qu’on émet `GC_ANY`, ou n’émettre la protection que sous `OPT.protection`.

### 3.8 Compilateur : shadowing de variables → auto-initialisation / UB

**Fichiers :** `meta/file.cl:120-125`, `compile/cgen.cl:122-139`, `meta/call.cl:356-385`, `compile/otool.cl:701-727`, `meta/pretty.cl:235-239`.

`let x := x + 1` dans une fonction prenant `x` génère :

```cpp
CL_INT x = _integer_((CL_INT)x + (CL_INT)1);
```

En C++, le `x` de droite est le nouveau `x` non initialisé (et non le paramètre) → comportement indéfini et sémantique fausse. Aggravé par le fait que les substitutions/renommages identifient les variables par `pname` seulement, pas par identité : collisions/captures possibles dans les `let`, `for`, macros et inlining.

**Correction :** noms internes uniques (gensym/index) pour les variables lexicales, ou variables temporaires pour les initialiseurs qui masquent un nom visible ; substitutions par identité de variable.

---

## 4. Findings élevés

### 4.1 Débordements de buffers et chaînes de format

| Emplacement | Problème |
|---|---|
| `kernel/Kernel.cpp:6898-6918` (`Ctracef`) | `char buf[10]` + copie non bornée du spécificateur de format, `buffer[2024]` avec `sprintf`, `va_arg(void*)` pour tous les types, boucle infinie sur `%` final, pas de `va_end`. |
| `kernel/Kernel.cpp:5188-5217` (`PortObject::put/prettyp`) | `sprintf("%f")` dans 256 octets : `1e300` écrit ~316 octets → débordement de pile ; `fixdot` fait `strcat(".0")` sans marge. |
| `kernel/Kernel.cpp:7171-7180` (`hex_I_integer`) | `char buf[10]` avec `%8lX` : jusqu’à 16 chiffres hexadécimaux + NUL sur LP64. |
| `meta/function.cl:881-884` (`strffloat`) | `sprintf(buf, f, d)` : `f` est un format fourni par l’appelant → faille de format string (`%n`) et débordement de `buf[1024]`. |
| `kernel/Kernel.cpp:7269-7279` (`substring_string`) | `m < n` donne `len` négatif → `makeString(len)` et `memcpy` avec `size_t` énorme. |
| `kernel/Kernel.cpp:9721-9741` (`explode_string`) | Séparateur vide : boucle/allocation jusqu’à épuisement ; `memcmp` peut lire au-delà de la fin. |
| `kernel/Kernel.cpp:7904-7914` (`tzset_string`) | `strcat(tmp, tz)` dans 256 octets ; `getenv("TZ")` devient pointeur pendant après `setenv`. |
| `kernel/Kernel.cpp:7787-7813` (`setenv_string`) | Sans `'='`, `v++` dépasse le NUL et `setenv(var, v, 1)` lit hors bornes. |
| `kernel/Kernel.cpp:10020-10067` (`unescape_string`) | `sscanf("%ld;", &c)` renvoie 1 même sans `;`, puis `while (*src != ';') src++` lit hors bornes. |
| `kernel/Kernel.cpp:8651-8661` (`entry_string1`) | `char path[8192]; strcpy/strcat` sur chemin et nom de fichier non bornés. |
| `kernel/Kernel.cpp:7052-7163` (`color_princ_string2`/`princ_string1`) | Bornes `i/j` insuffisantes, lecture de `*end`, longueur négative possible. |
| `kernel/Kernel.cpp:9816-9972` (`mime_encode/decode`) | `new[]` libéré par `delete` scalaire ; comparaison de pointeurs non liés `in > out` (UB). |
| `kernel/Kernel.cpp:5260-5413` (`freadline_port6`) | `separator` non initialisé si `seps->length == 0` ; fuites sur `longjmp`. |
| `kernel/Kernel.cpp:8241-8268` (`make_time_string`) | `struct tm atm` non initialisé ; accès `l[1..3]` sans vérifier la longueur de la liste. |
| `kernel/Kernel.cpp:8100-8230` (`make_date_string`) | `month_name[4]` non initialisé ; test `sscanf("%ld/%ld") == 3` impossible (devrait être 2). |
| `kernel/Kernel.cpp:8720-8757` (`fcopy_string`) | Écritures partielles ignorées, pas de gestion `EINTR`, TOCTOU/auto-copie. |
| `kernel/Kernel.cpp:10215-10242` (`decode64_port`) | Le padding `=` est compté comme donnée → octets nuls supplémentaires. |
| `kernel/Kernel.cpp:5484-5486`, `5636` (reader) | Condition octale impossible ; `if ((ClEnv->verbose = -1))` **assigne** `-1` à `verbose` à chaque littéral `\x`/`\h`. |
| `kernel/Kernel.cpp:5996-6004` (`CL_Oid`) | Écrit au-delà de la longueur logique demandée (15) en comptant sur le slack du chunk ; fragile. |

### 4.2 Allocateur et copie d’objets

- `newChunk()` (`1928-1968`) : la boucle de recherche lit `entryList[logList + 1]` (non initialisé / hors bornes) ; `increaseChunk()` (`1825-1839`) écrase `entryList[logList-1]` et peut perdre des chunks libres ; `gcChunk()` (`1904`) ignore la valeur retournée par `checkChunkIncrease()`, ce qui peut allouer un chunk perdu.
- `newShort()` (`1992`) : après échec de GC, `newLong(OPTIMIZE)` alloue un bloc long jamais recyclé par `sweepObject()` (fuite).
- `copy_bag()` (`2983-3002`) : `m = max(length, prealloc)` puis `upcpy(x+1, l->content+1, m)` copie `prealloc` éléments alors que la source n’en contient que `length` → lecture hors bornes (ex. `prealloc_list`).
- `copy_object()` (`5925-5936`) : `m = *SLOTADR(x,0)` lit la taille de chunk (capacité) et non le nombre de slots ; `y` est ajouté à `instances` avant que `y->isa` soit initialisée → crash possible si `addFast` déclenche un GC.
- `worldCongestion()` (`4396-4426`) : réallocations non atomiques, `hvfStack` surdimensionné ×4, état partiel si une réallocation échoue.
- `table::insertHash()` (`6576-6583`) retourne toujours `1`, même sans place libre.
- `property::operator()` 18 arguments (`6475-6482`) : `PUSH(arg17); PUSH(arg8);` au lieu de `arg18` → mauvais argument transmis.
- `find_which_property1()` (`6774-6799`) : `static ClaireClass* sts[21]` rempli sans vérifier `x <= 20`, et état statique non réentrant.

### 4.3 Processus, commandes et signaux

- `claire_shell` → `CL_system` → `system()` (`kernel/Kernel.cpp:5865`, `1815`) et `popen`/`bqexpand` (`meta/port.cl:2214`, `2233`) : exécution shell par conception ; toute entrée utilisateur non filtrée = injection de commande.
- Construction de ligne de commande Windows sans échappement correct (`9222-9321`) ; `argv` statique non réentrant et non rooté GC (`9281-9308`) ; échec `execve` dans le fils avec `Cerrorno`/`longjmp`.
- `kill_integer1()` (`8985-9011`) accepte `process <= 0` (`kill(0, SIGTERM)` / `kill(-1, ...)`).
- Boucles d’attente : `struct timeval` réutilisé après `select()`, erreurs/EINTR ignorés (`8962-9071`).
- `kernel_pop_signal()` (`4539-4575`) : `longjmp` possible pendant que `avoid_signal_handling == 1` et les signaux sont masqués.

### 4.4 Compilateur et protection GC générée

- `ERROR_FREE` (`include/claire.h:866`) utilisé par `stat_handle` (`compile/copt.cl:511-530`) : sur sortie normale d’un `try`, `cHandle` est décrémenté mais ni `ClAlloc->index` ni `base` ne sont restaurés → fuite de slots GC (57 occurrences dans `csrc/Core.cpp`).
- Protection GC heuristique dans le compilateur : `compile/ocall.cl:539-548` ne protège tous les arguments que si plus d’un argument « dangereux » ; `compile/copt.cl:537-545,723` force `GC_ANY` uniquement pour les nœuds AST `List/Set/Tuple`. Les commits récents (`ecf6962`, `f99fe28`, `b5b23cf`, `3717f61`) corrigent des protections manquantes au coup par coup — signe probable de trous restants.
- `compile/cgen.cl:155,157,692-703` : échappement des littéraux chaîne/caractère incomplet (octets de contrôle bruts, dépendance à `~S`/`print_char` et à l’état couleur).
- `compile/cgen.cl:36-91` : `bad_names` ne couvre pas tous les mots-clés C++ (`int`, `double`, `while`, `switch`, `struct`, `static`, `const`, `this`, `namespace`, etc.) → C++ invalide vérifié (`CL_INT int`, `property * double;`). `c_princ_string()` n’est pas injectif (`a.b` vs `a_b`-style).
- `compile/otool.cl:541-543` : `gcsafe?(property)` vérifie `self.range` pour toutes les restrictions au lieu de `x.range` → protection GC supprimée à tort possible.
- `meta/control.cl:768-800` (`Printf` interprété) : premier argument évalué deux fois, pas de vérification `nl <= length(larg)`, `larg[1]`/`larg[2]` sans contrôle de longueur, état sortie/couleur non restauré sur exception.
- `meta/cmdline.cl:787-836`, `compile/gusage.cl:562-565,621-639,780-785,353-413` : construction de commandes shell avec chemins/options/noms de modules non quotés → injection de commande.
- `meta/read.cl:463-484` : `extended_comment!` injecte du texte brut dans un littéral généré ; typo `s[n] != '['` au lieu de `s[i]`.
- `compile/cgen.cl:290`, `compile/gsystem.cl:429-433`, `compile/cgen.cl:235-237` : noms de fichiers/commentaires/headers injectés bruts dans du C++ généré (`*/`, retour ligne, `#include`).
- `meta/file.cl:161-220,316-333,640-657`, `meta/cmdline.cl:764-783` : nettoyage non exception-safe (`reader_pop`, `fclose`, restauration `fromp`/`OPTION_*`).
- `compile/ocall.cl:34-58` : `restriction!` peut manquer une correspondance exacte après une correspondance partielle.
- `compile/gsystem.cl:159-202` : `generate_files` supprime tous les `*.o`/`*.obj` des répertoires, même sans rapport avec le module compilé.
- `compile/ocall.cl:112-132`, `compile/gsystem.cl:358-364`, `compile/cgen.cl:566-567` : accès/casts sans vérifier la forme des AST → crash possible du compilateur.
- `compile/cgen.cl:477-480` : `else if` empêche de générer le wrapper tuple si un argument float existe.
- `meta/object.cl:238-243` : `store(a.graph, ...)` dupliqué dans `delete(table)`.
- `meta/object.cl:307-314` : `self_print(table)` peut lire `g[length+1]` si longueur impaire.
- `meta/port.cl:899-916` : `set_length(blob, n)` n’actualise pas `write_index`/`read_index` pour `n > alloc_length`.
- `compile/cgen.cl:274-276` / `compile/gsystem.cl:236-258` : mode `class2file` émet encore de la syntaxe Java dans des `.cpp`.
- `meta/pretty.cl:150-157`, `meta/method.cl:65-83`, `meta/object.cl:129-160` : restaurations de pile/base non exception-safe dans l’interpréteur.

---

## 5. Findings moyens / qualité

- `kernel/Kernel.cpp:7410-7418`, `7500-7515`, `7585-7590` : sondage de la table des symboles sans borne `i < maxHash` avant lecture.
- `kernel/Kernel.cpp:5975-5978` (`hash_list`) : division par `l->length` si longueur nulle.
- `kernel/Kernel.cpp:7677-7684` (`random_integer`) : peut retourner `n` (hors intervalle) pour `n > 30000`.
- `kernel/Kernel.cpp:7323-7338` (`nth_set_string`/`shrink_string`) : écriture dans des littéraux chaîne C (comportement indéfini même si cela « marche » sur ce build).
- `kernel/Kernel.cpp:7500-7515` (`symbol::make`) : stocke le pointeur `name` sans copie ; une chaîne mutable utilisée comme nom de symbole peut corrompre la table de hachage.
- `kernel/Kernel.cpp:5130-5138`, `5913-5920`, `6145`, `6194`, `6650`, `7475-7492` : divers `GC_PUSH` non appairés, déréférencements sans contrôle (`member_ask->definition[1]`, `symbolDebug`), états statiques non réentrants.
- `kernel/Kernel.cpp:930-935` : `_less_string` est bien lié à `_inf_equal` (`<=`) ; son nom est trompeur mais son comportement est cohérent pour `<=`.
- `compile/README` : documente un `jgen.cl` inexistant ; `kernel/README` décrit une organisation en fichiers séparés qui n’est plus celle compilée.

---

## 6. Hygiène du dépôt et du build

- `kernel/Kernel.cpp` est un monolithe de ~10 000 lignes concaténant 8 fichiers ; les fichiers `kernel/cl*.cpp` séparés sont obsolètes, non compilés et syntaxiquement cassés. Il faut soit les supprimer, soit rétablir une vraie séparation en unités de compilation.
- `stable2/csrc/Kernel.cpp` est une snapshot plus ancienne (mars 2024) divergente de `kernel/Kernel.cpp` (janvier 2026).
- `csrc/` et plusieurs en-têtes générés sont ignorés/non suivis ; le build dépend d’un binaire précompilé `stable2/claire` x86_64 et de chemins `Darwin-i386-g++...`.
- `Makefile:66` : `.claire_tmpclaire1` ne dépend pas de `meta/*.cl`, donc une modification des sources Claire du noyau ne déclenche pas la reconstruction de l’étape 1.
- `test/` ne contient que d’anciens tests C++ autonomes, non intégrés à une CI ; aucune suite automatisée de non-régression GC/compilateur.

---

## 7. Points positifs

- Modèle OID compact et allocateur original bien pensé (zones courtes/chunks, listes libres, marquage par signe de taille).
- Option `-gcstress` déjà présente : excellent outil pour révéler les bugs de protection GC, à intégrer en CI.
- Abstraction des ports/filtres et gestion centralisée des erreurs avec codes.
- Nombreuses API vérifient déjà les bornes (`nth_string`, `shrink_string`, `make_string_integer`, etc.).
- Le compilateur est clairement séparé entre optimiseur (`compile/o*.cl`) et backend C++ (`compile/g*.cl`, `compile/c*.cl`) ; le code généré ordinaire est lisible et le bootstrap `tmpclaire2` fonctionne.
- Activité de correction récente réelle sur les problèmes mémoire ; la base est exploitable, mais nécessite une consolidation systématique.

---

## 8. Plan de remédiation proposé

### P0 — à corriger immédiatement

1. Corriger la worklist GC / `gcStack` (`index`, `gcStack[0]`, `inside_gc`, exceptions) et `ERROR_FREE`.
2. Corriger `ClaireAllocation::kill()` (index d’en-tête, table des symboles, wrapper chaîne) et sécuriser/retirer `kill!`.
3. Corriger `memset` de `sTable` et borner tous les sondages de table de symboles.
4. Corriger les callbacks freeables pendant le sweep et le double marquage.
5. Corriger la boucle `EINTR` de `meta/port.cl`.
6. Corriger `Ctracef`, `PortObject::put/prettyp`, `strffloat`, `hex_I_integer`, `substring_string`, `explode_string`, `setenv_string`, `tzset_string`, `unescape_string`, `entry_string1`.
7. Corriger `stat_construct` (`GC_BIND`/`GC_ANY`) et le shadowing de variables dans le compilateur.

### P1 — fiabilisation

- Corriger `puti`/`bunint` et borner la désérialisation.
- Corriger `copy_bag`, `copy_object`, `newChunk`/`increaseChunk`, `worldCongestion`.
- Corriger les échappements de littéraux/identifiants C++, `bad_names`, `gcsafe?`, `Printf` interprété, `restriction!`.
- Rendre le chargement/compilation exception-safe (`load_file`, `eload`, `generate_file`, `-options`).
- Ajouter des tests systématiques : `-gcstress` sur boucles/allocations, ASan/UBSan, fuzzing reader/ports/sérialisation, tests de non-régression `kill!`, `substring`, `explode`, `tzset`, et tests de compilation de modules limites.
- Ajouter une CI reproductible (compilation du noyau, du compilateur, tests Claire, tests mémoire).

### P2 — structure

- Supprimer ou réparer les fichiers `kernel/cl*.cpp` obsolètes.
- Découper `kernel/Kernel.cpp` en unités de compilation réelles.
- Remplacer les buffers fixes par `std::string`/`snprintf`/`vsnprintf` et les `longjmp` par un mécanisme compatible avec les destructeurs C++.
- Documenter clairement les API dangereuses (`shell`, `popen`, `externC`, `unserialize`, `kill!`, `char*` non bornés).
- Corriger les dépendances Makefile (`meta/*.cl`) et nettoyer les snapshots divergents.

---

## 9. Annexe — commandes de vérification utilisées

```bash
# Syntaxe du noyau compilé
g++ -Iinclude -Wno-write-strings -fsyntax-only kernel/Kernel.cpp

# Vérification que les fichiers séparés ne compilent pas
g++ -Iinclude -Wno-write-strings -fsyntax-only kernel/clAlloc.cpp 2>&1 | grep error:
g++ -Iinclude -Wno-write-strings -fsyntax-only kernel/clEnv.cpp 2>&1 | grep error:

# Reproduction débordement gcStack
./tmpclaire2 -gcstress -eval 'for i in (1 .. 1000) (let l := list(i, i + 1) in l[1])' -q
./tmpclaire2 -s 0 0 -eval 'let r := 0 in (for i in (1 .. 20000) r := r + i, printf("~A\n", r))' -q

# Reproduction kill! tableau
./tmpclaire2 -eval '(let a := make_array(10, integer, 0) in (kill!(a), printf("ok\n")))' -q
```

---

## 10. Suivi de remédiation (2026-12-22)

**Branche :** `claire-3.8` (dernier commit de la vague : `bf0ab61`).

### 10.1 État des findings P0 / P1 / P2

| Domaine | Findings de l'audit | Statut | Commits principaux |
|---|---|---|---|
| GC / `gcStack` / `ERROR_FREE` | §3.1, §4.4 | Corrigé | `66d5173`, `043a32c` |
| Freeables (double marquage, callbacks hors sweep) | §3.4 | Corrigé | `043a32c` |
| `kill!` / `kill()` / table des symboles | §3.2, §3.3 | Corrigé | `d87c2ad` |
| E/S `EINTR` descriptors / sockets / `select` / `sleep` | §3.5, §4.3 | Corrigé | `e8d4e6f`, `accdf4c` |
| Sérialisation 64 bits et bornage | §3.6 | Corrigé | `e42a3d8`, `0f03d3c` |
| Compilateur : `stat_construct`, shadowing, littéraux, `bad_names`, `gcsafe?`, `restriction!`, `Printf` | §3.7, §3.8, §4.4 | Corrigé | `5a18846`, `0f03d3c` |
| Buffers / chaînes / IO / lecteur / allocateur | §4.1, §4.2 | Corrigé | `e42a3d8`, `accdf4c`, `bf0ab61` |
| Chargement / compilation exception-safe, `-options` | §4.4 | Corrigé | `782f8ac`, `5a18846` |
| Processus / signaux / `kill(0)` | §4.3 | Corrigé (revue signal restante documentée ci-dessous) | `0f03d3c`, `accdf4c` |
| Nettoyage `kernel/cl*.cpp`, `stable2/csrc/cl*.cpp`, fichiers release obsolètes | §6 | Corrigé | `19a58bb` |
| Dépendances Makefile `meta/*.cl`, en-têtes, docs déterministes | §6, P2 | Corrigé | `b8697a1` |
| API dangereuses documentées (`shell`, `externC`, `unserialize`, `kill!`, `char*`) | P2 | Corrigé | `accdf4c` (README) |

### 10.2 Points P2 assumés / non bloquants

- **`kernel/Kernel.cpp` non découpé** : décision de maintenir le monolithe unique pour cette release.
- **`longjmp` conservé** : remplacement complet par un mécanisme compatible RAII non réalisé dans cette vague.
- **`stable2`** : reste la base bootstrap 3.5.0 ; non resynchronisée avec 3.8 (un `make commit_stable` produirait un gros diff généré).
- **Tests / CI** : pas de base de tests dédiée ni de CI ajoutée (choix) ; la validation repose sur les commandes ciblées ci-dessous.
- **Qualité générée** : warnings résiduels `self-comparison`, `comma`, `dangling else` dans certains fichiers `csrc/` générés ; `kernel_pop_signal` / compteurs de signaux non `volatile sig_atomic_t` et appels non async-signal-safe.

### 10.3 Validation exécutée

- **Bootstrap complet** : `stable2/claire → tmpclaire1 → tmpclaire2` (step1 + step2) OK.
- **macOS arm64** :
  - smoke tests `tmpclaire2` et paquet `xlclaire-v3.8.0` OK ;
  - `-gcstress` sur boucles/allocations OK ;
  - `kill(0)` refusé proprement ;
  - sérialisation 64 bits aller-retour OK ;
  - compilation shadowing (`let x := x + 1`) vérifiée dans le C++ généré ;
  - génération `-apidoc` reproductible (deux passes identiques, liens valides) ;
  - reconstruction et build du paquet `xlclaire-v3.8.0` + `xlclaire-v3.8.0.tgz` OK.
- **Linux x86_64** : validation OK (retour utilisateur du 2026-12-22).

### 10.4 Commandes de non-régression recommandées

```bash
make tmpclaire2
./tmpclaire2 -gcstress -eval 'for i in (1 .. 2000) (let l := list(i, i + 1) in l[1])' -q
./tmpclaire2 -s 0 0 -eval 'let r := 0 in (for i in (1 .. 20000) r := r + i, printf("~A\n", r))' -q
./tmpclaire2 -eval '(let a := make_array(10, integer, 0) in (kill!(a), printf("ok\n")))' -q
./tmpclaire2 -eval 'printf("~S\n", substring("hello", 4, 2))' -q
./tmpclaire2 -eval 'printf("~S\n", explode("abc", ""))' -q
./tmpclaire2 -eval 'try kill(0) catch any printf("kill0 caught\n")' -q
./tmpclaire2 -eval 'let b := blob!() in (serialize(b, list(1,2,3)), set_index(b,0), printf("ser=~S\n", unserialize(b)))' -q
make public/ccmain.cl
```
