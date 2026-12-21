# Buxna Taoci Metamod + Hostage Suite — uputstvo za instalaciju i korišćenje

Verzija metamod dodatka: **v1.5** · Naziv koji prikazuje metamod: `Buxna Taoci Metamod` · Autor: `skuny`

---

## 1. Čemu služi

Dva dela koja rade zajedno, bez node alata, bez menjanja `.bsp` fajla mape i bez restarta servera:

**a) Metamod dodatak `hostage_cap`** (`hostage_cap_mm_*.so` / `.dll`) — drži broj taoca na mapi pod kontrolom:

- **GORNJA GRANICA (cap)** — kada igra treba da stvori (spawnuje) `hostage_entity` preko dozvoljenog broja, stvaranje se presreće i entitet se uklanja. Menadžer taoca u igri nikada ne vidi više od `cap`.
- **DOPUNA** — ako mapa ima manje taoca od `cap`, a postoji sačuvan set u `addons/amxmodx/configs/hostages/<mapa>.cfg`, taoci koji nedostaju stvaraju se na tim tačkama preko `pfnSpawn` iz game DLL-a — istim putem kojim idu i taoci iz same mape.
- **IZMENE U TOKU RADA** — dodavanje, pomeranje, brisanje, čuvanje, učitavanje i resetovanje taoca iz konzole **dok server radi**, usred mape.

Imena fajlova mapa ostaju ista kao originalna: klijenti ništa ne skidaju ponovo, a dva servera sa različitim `cap` mogu da dele iste `.bsp` fajlove.

**b) AMXX suite `cs16_hostage_suite.amxx`** — jedan AMXX dodatak koji zamenjuje pet starih: AI taoca (merdevine, čučanje), zaštitu, modele (`3dm_hossie01..04.mdl`) i tok runde. On čita `hostage_cap_value` i nikada ne stvara više taoca od `cap`. Detalji su u poglavlju 7.

> Važno: taoci stvoreni **usred runde** su pravi `CHostage` i vide se, ali **ne hodaju** — game DLL pravi svoj menadžer taoca samo pri učitavanju mape. Zato je tok rada „dodaj → sačuvaj → `changelevel`”: posle učitavanja mape svi taoci hodaju normalno.

---

## 2. Šta sadrzi folder

```
metamod suit/
  UPUTSTVO-SR.md          ovo uputstvo
  README.txt              isti sadržaj na engleskom (detaljnije)
  install.sh              bira pravu verziju i pokreće instalaciju iz podfoldera
  dist/                   gotove arhive (.tar.gz) — vidi poglavlje 12

  linux32/                PAKET ZA NORMALAN HLDS / ReHLDS (32-bitni)
    README.txt
    install.sh
    addons/hostagecap/dlls/hostage_cap_mm_i386.so        70312 B   (v1.5)
    addons/amxmodx/plugins/cs16_hostage_suite.amxx       34324 B
    addons/amxmodx/modules/reapi_amxx_i386.so           569620 B   (ReAPI 5.29)
    addons/amxmodx/configs/hostages/*.cfg                setovi po mapama
    addons/amxmodx/scripting/                            izvorni kod + reapi .inc (za ponovno prevođenje)
    models/3dm_hossie01..04.mdl                          modeli taoca
    tools/*.mjs                                          samo za računar na kome su mape

  linux64/                SAMO za 64-bitni engine
    ... isto, sa addons/hostagecap/dlls/hostage_cap_mm_amd64.so   79904 B  (v1.5)

  windows/                samo dodatak za cap: hostage_cap_mm.dll     285696 B  (v1.5)
  src/                    hostage_cap.cpp, hostage_cap.def, BUILD.txt (uputstvo za prevođenje)
```

AMXX fajlovi (`.amxx`, `.mdl`, `.cfg`) ne zavise od arhitekture, pa su `linux32/` i `linux64/` isti osim dodatka za cap.

---

## 3. Šta je potrebno

- Metamod **interfejs 5:13 ili noviji** (Metamod 1.19+, Metamod-P, Metamod-R).
- AMXX 1.10 (provereno na 1.10.0.5487) + ReAPI (za suite; sam dodatak za cap ne traži ReAPI).
- Linux: samo `libc.so.6`, najviša potrebna oznaka **GLIBC_2.7** — radi na svemu od glibc 2.7 do danas (i na starim CentOS/Debian sistemima).
- Windows DLL: traži Universal CRT (u Windows 10+; na starijim sistemima KB2999226).

---

## 4. Instalacija

### 4.1 Automatska (preporučeno)

**Prvo zaustavi server** — prepisivanje `.amxx` fajla koji je učitan ga kvari.

```sh
# iz foldera paketa:
./install.sh /putanja/do/hlds/cstrike            # sam prepozna platformu
./install.sh /putanja/do/hlds/cstrike linux32    # izričito 32-bitni
./install.sh /putanja/do/hlds/cstrike linux64    # izričito 64-bitni
./install.sh /putanja/do/cstrike windows         # Windows (iz Git Bash/MSYS)
```

Ili direktno skripta iz podfoldera: `./linux32/install.sh /putanja/do/cstrike`.

Instalater za Linux radi sledeće:

- kopira dodatak za cap u `addons/hostagecap/dlls/` i **briše pogrešnu arhitekturu** ako je tamo ostala;
- upisuje (i po potrebi osvežava) liniju u `addons/metamod/plugins.ini`;
- kopira `cs16_hostage_suite.amxx` u `addons/amxmodx/plugins/`;
- kopira `reapi_amxx_i386.so` u `addons/amxmodx/modules/`;
- kopira `.cfg` setove **samo ako već ne postoje** (da ne pregazi tvoje sačuvane pozicije);
- kopira modele `3dm_hossie01..04.mdl` u `cstrike/models/` — **prepisuje fajlove sa istim imenom**, pa ako si ih menjao, napravi rezervnu kopiju pre instalacije;
- ispiše upozorenje ako je `reapi` u `modules.ini` još pod komentarom.

### 4.2 Ručna instalacija

1. Kopiraj sadržaj foldera (`addons/` i `models/`) u `cstrike/`.
2. U `cstrike/addons/metamod/plugins.ini` dodaj **jednu** liniju:

```
linux addons/hostagecap/dlls/hostage_cap_mm_i386.so
```

za 64-bitni engine:

```
linux addons/hostagecap/dlls/hostage_cap_mm_amd64.so
```

za Windows (`windows/` paket):

```
win32 addons/hostagecap/dlls/hostage_cap_mm.dll
```

3. U `cstrike/addons/amxmodx/configs/modules.ini` ukloni znak za komentar ispred:

```
reapi
```

4. U `cstrike/addons/amxmodx/configs/plugins.ini` stavi komentar na stare pojedinačne hostage dodatke i dodaj:

```
cs16_hostage_suite.amxx
```

5. Pokreni server.

---

## 5. Provera da sve radi

U konzoli servera (ili preko rcon-a / HLSW):

```
meta list
```
Očekivano: `Buxna Taoci Met  RUN  ...  v1.5`.

```
hostage_cap
```
Ispisuje trenutni cap (podrazumevano `2`).

```
hostage_status
```
Ispisuje: mapu, cap, broj taoca u svetu igre i broj sačuvanih tačaka.

```
amx_plugins
```
Očekivano: `Hostage Suite 1.0  running`.

Posle svakog učitavanja mape u logu se vidi ovakav blok:

```
hostage_cap: map load, cap=2
hostage_cap: hostage_entity 1 spawned
hostage_cap: hostage_entity 2 spawned
hostage_cap: hostage_entity 3 skipped (cap 2)
hostage_cap: map ready, 2 hostage(s) in the world, 1 skipped (cap 2)
```

---

## 6. Komande

Sve komande rade **dok server radi** — bez restarta, bez promene mape, bez node alata.

| Komanda | Šta radi |
|---|---|
| `hostage_status` | mapa, cap, taoci u svetu igre, sačuvane tačke |
| `hostage_cap` | prikazuje cap |
| `hostage_cap <n>` | postavlja cap (1..32, podrazumevano 2); primenjuje se pri sledećem učitavanju mape |
| `hostage_cap_value <n>` | isti cap kao obična promenljiva (za `server.cfg` i za AMXX suite) |
| `hostage_cap_debug <0\|1>` | `1` upisuje u log svako stvaranje tanca koje prođe kroz hook |
| `hostage_add` | stvara tanca **na tvom mestu**, odmah |
| `hostage_add <x> <y> <z> [yaw]` | stvara tanca na zadatoj tački |
| `hostage_add <igrač>` | stvara tanca gde igrač stoji |
| `hostage_del <n>` / `hostage_del <igrač>` | izbacuje tanca iz igre trajno i briše njegovu sačuvanu tačku |
| `hostage_move <n> <igrač>` | pomera tanca `n` na mesto gde igrač trenutno stoji |
| `hostage_move <n> <x> <y> <z> [yaw]` | pomera tanca `n` na tačku |
| `hostage_save` | upisuje `<mapa>.cfg` iz trenutnog stanja u svetu igre |
| `hostage_load` | ponovo čita `<mapa>.cfg` (primenjuje se pri sledećem učitavanju mape) |
| `hostage_reset` | briše `<mapa>.cfg` |

### 6.1 Komanda `hostage_add` bez argumenata

Komanda iz konzole u ovom engine-u ne dobija indeks klijenta koji ju je pokrenuo, pa dodatak ne može da zna ko je kucao. Zato:

- koristi **jedinog čoveka** u serveru (botovi sa `FL_FAKECLIENT` se preskaču);
- ako u serveru nema čoveka, ili ih ima više, komanda **ne pogađa** nego kaže:

```
no single human player in the server to place it at - hostage_add <player> names one, or hostage_add <x> <y> <z>
```

U tom slučaju navedi igrača (`hostage_add #12`) ili koordinate.

### 6.2 Kako se zadaje igrač

`<igrač>` je `#<userid>` (vidi `status`) **ili** deo imena, bez obzira na velika i mala slova (npr. `hostage_move 3 skuny`).

Engine ne prihvata navodnike u komandama: `hostage_add "Ronin Marmot"` stiže kao tri argumenta i komanda pada na „usage”. Za ime sa razmakom koristi `#<userid>`.

### 6.3 Cap je gornja granica, a ne cilj

`hostage_cap 3` **ne stvara** tri tanca samo po sebi — dozvoljava najviše tri. Koliko će ih biti zavisi od toga koliko tačaka ima u `<mapa>.cfg` (i koliko ih mapa sama stvara). Ako je cap 3, a sačuvane su 2 tačke, dobićeš 2 tanca.

Isto važi i za `hostage_add`: komanda odbija dodavanje ako je svet igre već na cap-u, pa se cap ne može prekoračiti.

### 6.4 Zašto `hostage_del` samo sklanja tanca

`pfnRemoveEntity` oslobađa edikt na koji menadžer taoca u game DLL-u i dalje pokazuje — sledeći `think` čita oslobođenu memoriju, i to je bio crash. Ovaj engine interfejs ne izlaže `pfnTakeDamage` / `pfnTraceAttack` / kill, pa nema bezbednog načina da se pravi `CHostage` ubije.

Zato `hostage_del` radi ono što je bezbedno: taoc postaje nevidljiv, ne-solidan, `FL_NOTARGET`, premešta se daleko ispod mape (−8192 Z), izlazi iz brojanja, a njegova sačuvana tačka se briše iz `<mapa>.cfg` da se ne vrati. Sam edikt se vraća engine-u pri sledećem učitavanju mape.

---

## 7. AMXX suite — `cs16_hostage_suite.amxx`

Suite je **jedan** `.amxx` fajl koji zamenjuje pet starih AMXX dodataka. Svi delovi rade u istom plugin-u i dele isto stanje, pa više ne čitaju tuđe vrednosti iz `pev_iuser*` polja na taocima — to je bio izvor bagova kada su se ti dodaci učitavali zajedno.

| Deo | Prefiks | Bivši dodatak | Šta radi |
|---|---|---|---|
| AI taoci | `prom_*` | `prometheus.amxx` | merdevine, čučanje, otvaranje vrata, skok, pad sa visine |
| Zaštita taoca | `prot_*` | `hp.amxx` | taoci ne primaju štetu; na mapama bez taoca se sam isključuje |
| Modeli | `mdl_*` | `cs16_hostage_models.amxx` | bikini modeli `3dm_hossie01..04`, čučeća poza |
| Uređivanje | `ed_*` | `cs16_hostage_editor.amxx` | `save` / `load` / `list` setova, pomeranje taoca |
| Tok runde | `rf_*` | `cs16_round_flow.amxx` | prvi CT koji uzme tanca produžava rundu |

### 7.1 Šta treba da bi radio

- AMXX 1.10 (provereno na 1.10.0.5487).
- **ReAPI modul** — u `addons/amxmodx/configs/modules.ini` ukloni znak za komentar ispred `reapi`. Uz paket dolazi `reapi_amxx_i386.so` (ReAPI 5.29).
- U `addons/amxmodx/configs/plugins.ini` isključi stare dodatke i uključi suite:

```
;prometheus.amxx
;hp.amxx
;cs16_hostage_models.amxx
;cs16_hostage_editor.amxx
;cs16_round_flow.amxx
cs16_hostage_suite.amxx
```

Stari `prometheus.amxx` i suite ne smeju da rade zajedno — tukli bi se oko istih polja na taocima.

### 7.2 Podela posla: suite ne stvara tance

Ovo je namerno i važno:

- **stvaranje i broj** taoca drži metamod dodatak `hostage_cap` (poglavlje 6): `hostage_add`, `hostage_del`, cap;
- **suite** čita cap iz `hostage_cap_value` i nikada ne stvori više taoca od njega. Ako metamod dodatak nije učitan, ta vrednost je `0` i ostaje staro ponašanje;
- oba dela pišu i čitaju **isti** fajl `addons/amxmodx/configs/hostages/<mapa>.cfg`, pa `hostage_save` i `amx_hostage_save` daju isti rezultat.

Komande `amx_hostage_add`, `amx_hostage_del` i `amx_hostage_clear` su izbačene: taoc stvoren usred runde nema slot u menadžeru taoca, stoji u mestu i ne može se spasiti. Za dodavanje i brisanje koristi `hostage_add` i `hostage_del`.

### 7.3 Komande suite-a

Sve traže `ADMIN_RCON` (isti nivo kao rcon) i rade iz konzole igrača i iz rcon-a.

| Komanda | Šta radi |
|---|---|
| `amx_hostage_count` | broj taoca na mapi |
| `amx_hostage_move [entindex]` | dovlači tanca kojeg gledaš (ili `entindex`) na tvoje mesto |
| `amx_hostage_save` | upisuje sve tance na mapi u `<mapa>.cfg` |
| `amx_hostage_load` | primenjuje `<mapa>.cfg` odmah |
| `amx_hostage_list` | ispisuje sačuvane tačke sa brojevima |
| `amx_hostage_unsave <n>` | briše tačku `n` iz fajla |
| `amx_hostage_reset` | briše ceo set (mapa se vraća na svoje tance) |
| `amx_hostage_models` | ispisuje precache-ovane modele, sekvence i tance |
| `amx_hostage_model <1\|0>` | `1` bikini modeli, `0` model koji mapa daje |
| `amx_hostage_ducktest [sek]` | na `sek` sekundi forsira čučeću pozu (provera animacije) |
| `amx_extend <sek>` | dodaje sekunde rundi koja upravo traje |

Iz igre, preko `say`, rade i: `/hostage_count`, `/hostage_move`, `/hostage_save`, `/hostage_load`, `/hostage_reset`, `/hostage_list`, `/hostage_unsave <n>`.

`amx_hostage_move` bez argumenta pomera tanca kojeg gledaš — najbrži način da postojeći taoc ode na novo mesto.

### 7.4 Promenljive (cvari)

Mogu u `server.cfg` ili `addons/amxmodx/configs/amxx.cfg`.

| Cvar | Podrazumevano | Šta radi |
|---|---|---|
| `hm_enable` | `1` | uključuje/isključuje modele bez skidanja dodatka |
| `hm_models` | `models/3dm_hossie01.mdl … 04.mdl` | modeli, dele se taocima redom |
| `hm_duck_seq` | `crouchstand` | sekvenca koja se igra dok taoc čuči |
| `hm_duck_pose` | `1` | `0` prepušta čučanje samo AI-ju |
| `hostage_can_duck` | `1` | taoci mogu da čučnu |
| `hostage_climb_speed` | `256.0` | brzina penjanja uz merdevine |
| `hostage_directional_ladders` | `1` | merdevine po smeru |
| `hostage_fall_damage` | `1.0` | koeficijent štete pri padu |
| `hostage_fall_penalty` | `1` | kazna za igrača ako taoc pogine pri padu |
| `hostage_use_door_distance` | `64.0` | na kojoj daljini taoc otvara vrata |
| `hostage_jump_delay` | `0.25` | pauza između skokova |
| `hostage_jump_speed` | `256.0` | brzina skoka |
| `rf_enable` | `1` | uključuje tok runde |
| `rf_extend` | `30` | koliko sekundi plaća jedan taoc pri prvom dodiru |
| `rf_once` | `0` | `1` = samo prvi taoc u rundi plaća |
| `rf_max` | `120` | najviše sekundi koje taoci mogu da dodaju jednoj rundi |

`hp_slap_value`, `hp_ban_time`, `hp_punishment`, `hp_showblood` i `hp_blockteam` ostaju registrovani da se stare konfiguracije ne lome, ali u ovom buildu zaštita radi kao **potpuna zabrana** — taoc ne može da primi štetu ni od koga, a pucanje na tanca se ne kažnjava.

### 7.5 Tok runde (`rf_*`)

Prvi CT koji pritisne `+use` na tanca dobija `rf_extend` sekundi za rundu koja traje — plaća se po taocu, pa četiri tanca vrede četiri produženja, a ponovno korišćenje istog tanca ne plaća ništa. `rf_max` ograničava koliko taoci ukupno mogu da dodaju jednoj rundi; `amx_extend` (admin) nije ograničen. Bonus ide i botovima, jer bot hvata tanca istim putem.

Modeli se precache-uju pri učitavanju mape; model koji nedostaje se preskoči i upiše u log, pa greška u `hm_models` ne može da obori učitavanje mape.

---

## 8. Uobičajen tok rada

Postavi cap na 3, stvori tanca gde stojiš, pomeri ga gde treba, sačuvaj i učitaj mapu:

```
hostage_cap 3
hostage_add                       # taoc odmah, na tvom mestu
hostage_move 3 skuny              # ili ga postavi tamo gde neko stoji
hostage_save                      # ta tačka je sada u <mapa>.cfg
changelevel cs_bikini             # mapa se diže sa 3 tanca, svi hodaju
hostage_del 3                     # izbačen iz igre odmah, tačka obrisana
```

Napomene:

- `hostage_save` i `hostage_reset` menjaju **samo fajl** — svet igre zadržava svoje tance do `hostage_del` ili do sledećeg učitavanja mape.
- `hostage_load` takođe menja samo ono što će se primeniti pri sledećem učitavanju mape.
- Promena cap-a se primenjuje pri sledećem učitavanju mape — tada i taoci koje dodatak stvori dobijaju menadžer iz game DLL-a i hodaju.

---

## 9. Format sačuvanog seta

`addons/amxmodx/configs/hostages/<mapa>.cfg`, jedna tačka po liniji, `//` ili `;` počinje komentar:

```
// cs_bikini hostage set - x y z yaw
380.4 -19.6 -560.0 45.0
-760.0 336.0 -416.0 4.0
934.4 -844.6 -443.2 -15.3
```

Uz paket dolaze setovi za: `cs_assault`, `cs_assault_upc`, `cs_bikini`, `cs_cock`, `cs_havana`, `cs_italy`, `cs_office`, `cs_rio`. Za novu mapu: `hostage_add` + `hostage_move` + `hostage_save`.

Set se čita za mapu koja se učitava; ime fajla je ime mape bez `.bsp`.

---

## 10. Ograničenja i poznati detalji

- **Taoci stvoreni usred runde ne hodaju.** Hodanje i spasavanje tako stvorenog tanca nisu provereni u igri; pun efekat se dobija posle `changelevel`.
- **Mapa sa više taoca u `.bsp`** i dalje ih ima u fajlu — samo se ne stvaraju preko cap-a. Fajl mape se ne menja.
- **`hostage_cap` je komanda, a ne cvar.** Ovaj engine odbija komandu koja se zove isto kao postojeći cvar (`Cmd_AddMallocCommand: "hostage_cap" already defined as a var`). Zato cap postoji i kao `hostage_cap_value` za `server.cfg` i za AMXX.
- **Broj taoca se čita iz liste edikta** koju daje `pfnServerActivate`, ne preko `pfnFindEntityByString` — na ReGameDLL ta pretraga vraća edikte koji ne odgovaraju traženoj klasi i nikad ne dođe do kraja.
- **Linux verzije su proverene samo statički** (klasa ELF-a, mašina, uvezeni simboli). Nijedan `.so` još nije učitan metamodom na pravom Linux serveru — prvi `meta list` na Linuxu je pravi test.
- **`windows/` paket sadrži samo dodatak za cap**; AMXX suite ima svoj Windows paket.

---

## 11. ReAPI i 32 vs 64 bita

- Uz oba Linux foldera ide `reapi_amxx_i386.so` (ReAPI 5.29) i odgovarajući `reapi*.inc` fajlovi sa zaglavljima.
- Dodatak za cap **ne koristi ReAPI** — on je ispod AMXX-a u metamodu i hvata samo `pfnSpawn` / `pfnServerActivate`, pa se oba učitavaju zajedno bez sukoba.
- **ReAPI 5.29 postoji samo kao 32-bitna Linux verzija.** 64-bitni AMXX traži `reapi_amxx_amd64.so`, pa u `linux64/` taj fajl stoji neiskorišćen.
- **Normalan `hlds_linux` i ReHLDS su 32-bitni** → koristi `linux32/`.
- `linux64/` je samo za 64-bitni engine; ako u `meta list` piše `badf load`, engine je 32-bitni i učitan je pogrešan build.
- Za 64-bitni Linux stack danas ne postoji zvaničan 64-bitni Metamod za HLDS/ReHLDS, pa je `linux64/` upotrebljiv samo uz 64-bitni fork engine-a sa svojim 64-bitnim metamodom.

---

## 12. Arhive (`dist/`)

U folderu `dist/` su spakovani folderi tačno onako kako treba da se raspakuju na server:

| Arhiva | Sadržaj |
|---|---|
| `buxna-taoci-metamod-v1.5-linux32.tar.gz` | `buxna-taoci-metamod-v1.5-linux32/` (README, install.sh, addons, models, tools, UPUTSTVO-SR.md) |
| `buxna-taoci-metamod-v1.5-linux64.tar.gz` | isto za 64-bitni |
| `buxna-taoci-metamod-v1.5-windows.tar.gz` | `windows/` paket (samo dodatak za cap) |

Uz arhive je i `dist/SHA256SUMS`; provera pre raspakivanja:

```sh
sha256sum -c SHA256SUMS
```

Svaka arhiva ima tačno jedan folder na vrhu (npr. `buxna-taoci-metamod-v1.5-linux32/`), bez apsolutnih putanja i bez `./` prefiksa.

Raspakivanje i instalacija:

```sh
tar -xzf buxna-taoci-metamod-v1.5-linux32.tar.gz
cd buxna-taoci-metamod-v1.5-linux32
./install.sh /putanja/do/hlds/cstrike
```

`install.sh` u arhivi zadržava dozvolu za izvršavanje. `addons/` i `models/` se kopiraju u `cstrike/` tako da se struktura poklapa 1:1.

---

## 13. Uklanjanje

1. Ukloni liniju `hostagecap/dlls/hostage_cap_mm` iz `addons/metamod/plugins.ini`.
2. Ukloni `cs16_hostage_suite.amxx` iz `addons/amxmodx/plugins.ini` (i vrati stare dodatke ako ih imaš).
3. Restartuj server.
4. Po želji obriši `addons/hostagecap/`, `addons/amxmodx/configs/hostages/` i modele koje si dodao.

Dodatak ne piše u `.bsp` fajlove ni u AMXX fajlove; jedino što sam pravi su `<mapa>.cfg` setovi.

---

## 14. Rešavanje problema

| Simptom | Uzrok / rešenje |
|---|---|
| `meta list` ne vidi dodatak | linija u `plugins.ini` nije tačna ili fajl nije kopiran; proveri `addons/hostagecap/dlls/` |
| `meta list` prikazuje `badf load` | pogrešna arhitektura (64-bitni `.so` na 32-bitnom engine-u ili obrnuto) |
| `hostage_cap` ne menja broj taoca odmah | cap se primenjuje pri sledećem učitavanju mape: `changelevel <mapa>` |
| `hostage_cap 3`, a i dalje 2 tanca | cap je granica; dodaj treću tačku (`hostage_add` + `hostage_save`) |
| `hostage_add` javlja „no single human player” | u serveru nema čoveka (samo botovi) ili ih je više: `hostage_add #<userid>` ili koordinate |
| `hostage_add <ime> <prezime>` traži argumente | engine ne prihvata navodnike; koristi `#<userid>` |
| `hostage_save` ne menja tance u svetu igre | upisuje samo fajl; svet igre menjaš sa `hostage_del` ili `changelevel` |
| upozorenje za `reapi` posle instalacije | ukloni komentar ispred `reapi` u `addons/amxmodx/configs/modules.ini` |
| `hostage_del` ne uklanja tanca iz brojanja | proveri `hostage_status`; taoc izlazi iz broja i nestaje sa mape, edikt se vraća pri sledećem učitavanju mape |
