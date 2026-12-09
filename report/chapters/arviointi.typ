= Arviointi

// Aikamuoto tässä luvussa: IMPERFEKTI ("Malleja arvioitiin...", "Validointijaksolla saavutettiin...").
// Tyyli: Tiukka empiirinen raportointi, tulostaulukot, erillinen virheanalyysi (Error Analysis).

Tässä luvussa arvioitiin kehitetyn artefaktin tekninen eheys ja koneoppimismallien ennustekyky. Arviointi jaettiin neljään osa-alueeseen: dataputken laadunvarmistukseen, mallien empiiriseen vertailuun aikasarjajaolla, syventävään virheanalyysiin (mukaan lukien konseptiajautuma) sekä käyttöliittymän toiminnalliseen todentamiseen.

== Arviointiasetelma ja mittarit

Urheiludatan aikasarjaluonteen vuoksi satunnainen ristiinvalidointi olisi aiheuttanut vakavaa datavuotoa tulevaisuudesta menneisyyteen. Kaikki projektin mallit arvioitiin tiimissä sovitulla tiukalla kronologisella jaolla runkosarjaotteluille (`is_played = true`, `game_type = 2`):
- *Opetusjoukko (Train):* Ottelupäivät 30.11.2024 saakka (monikautisessa tuotantokoulutuksessa kaudet 2022--2023, 2023--2024 ja kauden 2024--2025 alku, yhteensä N = 3~010 ottelua; yksittäisen kauden 2024--2025 lineaarikokeiluissa N = 386).
- *Validointijoukko (Validation):* 1.12.2024--28.2.2025 (N = 560 ottelua), jota käytettiin hyperparametrien (esim. $C$, $alpha$, puun syvyys) säätöön ja tuotantomallien valintaan.
- *Testijoukko (Holdout Test):* 1.3.2025 eteenpäin (täydessä monikautisessa aineistossa kauden 2024--2025 loppu, kausi 2025--2026 sekä kauden 2026--2027 alku, yhteensä N = 1~939 ottelua; yksittäisen kauden 2024--2025 lopussa N = 366). Testijoukkoa ei käytetty mallien koulutuksessa eikä hyperparametrien valinnassa.

Koska luokkajakauma NHL:ssä on epätasapainoinen kotiedun vuoksi (~54,5 % kotivoittoja) @swartz2014, mallien ensisijaisiksi arviointimittareiksi valittiin aidot todennäköisyyspisteytyssäännöt (engl. _proper scoring rules_) @niculescu2005 @porela2024:
- *Log Loss (ristientropia):* Rankaisee voimakkaasti itsevarmoista mutta vääristä todennäköisyysarvioista. Kolikonheiton arvo on $ln(2) approx 0","6931$ ja naiivin kotietupriorin arvo tyypillisesti noin 0,682--0,690.
- *Brier Score:* Ennustetun todennäköisyyden ja toteutuneen binäärituloksen keskineliövirhe (pienempi on parempi; kolikonheitto 0,2500). Mittaa samanaikaisesti todennäköisyyksien kalibrointia ja tarkkuutta.
- *ROC-AUC:* Mittaa mallin järjestys- ja erottelukykyä yli kaikkien kynnysarvojen (0,500 = satunnainen arvaus).
- *Accuracy (%):* Binäärisen 0,50-kynnyksen osumatarkkuus, jota raportoitiin toissijaisena tulkintamittarina.

== Dataputken laadunvarmistus ja suorituskyky

Medallion-dataputken oikeellisuus varmennettiin 47 automaattisella dbt-testillä (`dbt test`), jotka kattoivat Bronze-, Silver- ja Gold-kerrokset. Testit tarkistivat pääavainten uniikkiuden (`game_id`), kriittisten kenttien täydellisyyden (`not_null`), tuloslippujen loogisen eheyden sekä joukkuejatkuvuuden auditoinnin: testeillä varmistettiin, ettei mikään `(season, lineage_id)`-pari vastannut useampaa virallista joukkuetta ja että Utah Hockey Clubin (UTA) kauden 2024--2025 prior-metriikat vastasivat täsmällisesti Arizona Coyotesin (ARI) kauden 2023--2024 tilastoja.

Suorituskykytestauksessa koko 10 dbt-mallin ketjun ajaminen paikallisella DuckDB-tietokannalla kesti yhden kauden aineistolla (1~504 ottelua ja 32 joukkueen metriikat) keskimäärin 1,08 sekuntia. Nopea suoritusaika mahdollisti piirremuokkausten ja datavuotokorjausten nopean iteroinnin ilman ulkoista laskentainfrastruktuuria.

== Mallien empiirinen vertailu

=== Tuotantomallien tulokset täydellä monikautisella aineistolla

Tuotantoputkessa (`scripts/train_and_save_best_model.py`) koulutettiin molemmat lopulliset ehdokasmallit täydellä monikautisella aineistolla (opetus N = 3~010, validointi N = 560, holdout-testi N = 1~939) samalla 19 numeerisen piirteen ja joukkueidentiteettien matriisilla. Tulokset on esitetty taulukossa @tbl-prod-results.

#figure(
  table(
    columns: (auto, auto, auto, auto, auto, auto),
    inset: 6pt,
    align: (left, left, right, right, right, right),
    table.header(
      [*Malli*], [*Aineisto (N)*], [*Log Loss*], [*Brier*], [*ROC-AUC*], [*Tarkkuus*],
    ),
    [Calibrated Ridge ($alpha = 50$)], [Validointi (560)], [0,6673], [0,2377], [0,6111], [*59,46 %*],
    [XGBoost (`depth=3`)], [Validointi (560)], [*0,6657*], [*0,2368*], [*0,6171*], [57,50 %],
    [Calibrated Ridge ($alpha = 50$)], [Holdout-testi (1~939)], [0,6893], [0,2479], [*0,5660*], [54,67 %],
    [XGBoost (`depth=3`)], [Holdout-testi (1~939)], [*0,6885*], [*0,2474*], [0,5647], [*54,87 %*],
  ),
  caption: [Tuotantoputken (`train_and_save_best_model.py`) validointi- ja holdout-testitulokset. Parhaat arvot kussakin jaksossa on lihavoitu.],
) <tbl-prod-results>

Validointijaksolla molemmat tuotantomallit ylittivät selkeästi kirjallisuuden mukaisen naiivin kotietutason (Log Loss ~0,690, ROC-AUC 0,500) @porela2024 ja saavuttivat NHL-ennustamisen realistisen kärkitason (57,5--59,5 % tarkkuus, ROC-AUC > 0,61). Calibrated Ridge saavutti korkeimman osumatarkkuuden (59,46 %), kun taas XGBoost saavutti marginaalisesti alhaisemman Log Lossin (0,6657 vs. 0,6673) ja korkeamman ROC-AUC:n (0,6171 vs. 0,6111). Tarkempi vertailu samalle validointijaksolle ja kauden 2024--2025 aineistolle laskettuihin baseline-malleihin esitetään alaluvussa 4.3.2.

=== Vertailu baseline-malleihin, regularisointiin ja puumalleihin

Yksittäisen kauden 2024--2025 lineaaristen mallien vertailukokeiluissa (`notebooks/linear_and_probabilistic_models.py`, opetus N = 386, validointi N = 560, kauden lopun testi N = 366) todennettiin, että koneoppimismallit paransivat ennusteita sekä naiiviin kotietuprioriin että sarjataulukkobaselineen nähden:
- *Naiivi kotietupriori ($p approx 0","54$):* Kauden lopun testijoukon Log Loss oli 0,6818, Brier Score 0,2443 ja ROC-AUC 0,5000.
- *Sarjataulukkobaseline (`in_season_win_pct_diff`):* Saavutti vahvan erottelukyvyn (ROC-AUC 0,625), mutta sen todennäköisyydet olivat heikommin kalibroituja (Log Loss 0,6769, Brier Score 0,2419).
- *Sprint 1:n joukkueidentiteetti-baseline (LR, $C = 0","1$):* Tarjosi vahvan vertailukohdan (testitarkkuus 61,75 %, Log Loss 0,6725), mutta ilman dynaamisia lepo- ja rasituspiirteitä.
- *L1-Lasso vs. L2/Calibrated Ridge:* $L_1$-regularisoitu logistinen regressio karsi piirteitä liian aggressiivisesti (testin Log Loss 0,6932), kun taas Platt-kalibroitu Ridge saavutti saman kauden lopussa parhaan todennäköisyyskalibroinnin (testin Log Loss 0,6697 ja Brier Score 0,2384 joukkueidentiteeteillä; yhdistetyllä piirrejoukolla Log Loss 0,6728 ja Brier Score 0,2399).

#figure(
  table(
    columns: (2.2fr, 1fr, 1fr, 1fr, 1fr),
    align: (left, right, right, right, right),
    stroke: 0.5pt + luma(150),
    fill: (col, row) => if row == 0 { rgb("f0f4f8") } else if calc.even(row) { rgb("fafafa") } else { none },
    [*Malli*], [*ROC-AUC*], [*Log Loss*], [*Brier Score*], [*Accuracy*],
    [XGBoost], [0.6214], [0.6664], [0.2370], [0.5964],
    [HistGradientBoosting], [0.6115], [0.6702], [0.2388], [0.5964],
    [CatBoost], [0.6061], [0.6716], [0.2396], [0.5964],
    [Random Forest (100 trees)], [0.5958], [0.6737], [0.2405], [0.5750],
    [Decision Tree (depth=4)], [0.5471], [0.6924], [0.2494], [0.5429],
    [Naive Baseline], [0.5000], [0.6878], [0.2473], [0.5571],
  ),
  caption: [Puumallien vertailu validointijaksolla (1.12.2024–28.2.2025).],
) <fig-puumallit-validointi>

*Lisähypoteesien tulokset:*
Joukkuetunnisteiden lisäys HistGradientBoosting-malliin muutti ROC-AUC-arvoa 0.6115 $arrow$ 0.6124 ja Log Lossia 0.6702 $arrow$ 0.6721 (Accuracy 0.5964 $arrow$ 0.5875), mikä osoittaa tilastollisten piirteiden riittävyyden ilman kategorisia joukkuetunnisteita. Puuttuvien arvojen paikkauksessa päätöspuulla siirtyminen SimpleImputerista (mediaani) KNNImputeriin muutti ROC-AUC:ta 0.5471 $arrow$ 0.5471, Log Lossia 0.6924 $arrow$ 0.6924 ja Brier-pisteytystä 0.2494 $arrow$ 0.2494 (Accuracy pysyi arvossa 0.5429). Tämä vahvistaa, että kauden alun liukuvien keskiarvojen korvaaminen naapuripelien arvoilla ei tuo merkittävää parannusta yksinkertaiselle matalalle päätöspuulle, jolloin kevyempi mediaani-imputointi tai puuttuvia arvoja sisäisesti käsittelevät gradient boosting -mallit ovat perustellumpia.

== Virheanalyysi ja konseptiajautuma

Taulukon @tbl-prod-results silmiinpistävin empiirinen havainto oli suorituskyvyn heikkeneminen validointijaksosta (tarkkuus 59,46 % / 57,50 %, Log Loss ~0,666) laajennetulle holdout-testijaksolle (tarkkuus 54,67 % / 54,87 %, Log Loss ~0,689). Mallien virhekäyttäytymistä analysoitiin järjestelmällisesti neljästä näkökulmasta:

+ *Konseptiajautuma (Concept Drift) yli kauden vaihtumisen:* Tuotantomallit koulutettiin datalla 30.11.2024 saakka, mutta holdout-testijoukko (N = 1~939) kattoi kaikki pelatut runkosarjaottelut 1.3.2025 alkaen kausien 2025--2026 ja 2026--2027 läpi. Vertailu yksittäisen kauden 2024--2025 lopun testijoukkoon (N = 366, jossa Calibrated Ridgen Log Loss säilyi tasolla 0,6697--0,6728) todensi ajautuman vaikutuksen suoraan: kun malli joutui ennustamaan kahden uuden kauden otteluita ilman uudelleenkoulutusta, muuttuneet kokoonpanot ja valmennukset vanhensivat erityisesti one-hot-koodattujen joukkueidentiteettien painot ja nostivat Log Lossin tasolle 0,6893.
+ *Loppukauden pelillinen dynamiikka (maalis--huhtikuu):* Testijakson alkuosa sijoittui runkosarjan loppuun, jolloin pudotuspelipaikkansa jo varmistaneet kärkijoukkueet lepuuttivat avainpelaajiaan ja pudotuspelien ulkopuolelle jääneet joukkueet peluuttivat nuoria kokoonpanoja. Tämä rikkoi runkosarjan keskivaiheilla opitun suhteen joukkueen kausivahvuuden ja yksittäisen ottelun voittotodennäköisyyden välillä.
+ *Puuttuvat ottelupäivän muuttujat:* Koska syötedata ei sisältänyt tietoa loukkaantumisista eikä aloittavasta maalivahdista (ykkösmaalivahti vs. kakkosmaalivahti), mallit tekivät systemaattisia virheitä otteluissa, joissa suosikkijoukkue pelasi varamaalivahdilla tai kärkipelaajien ollessa sivussa.
+ *Tasaiset ottelut (`TOSS-UP`) ja mallien erimielisyydet (`SPLIT`):* Kalibroitujen todennäköisyyksien luonteen mukaisesti ennustevirheet painottuivat erityisesti tasaisiin `TOSS-UP`-luokan otteluihin (kotivoittotodennäköisyys 45--55 %), joissa jääkiekon sisäinen satunnaisuus -- kuten jatkoajat ja voittomaalikilpailut -- dominoi, ja joissa myös Calibrated Ridge ja XGBoost päätyivät herkimmin keskenään eri voittajaennusteeseen (`SPLIT`). Tämän ilmiön tuore empiirinen jakautuma raportoidaan alaluvun 4.5 takaisintestauksessa.

== Kalibroinnin ja käyttöliittymän toiminnallinen arviointi

Todennäköisyyksien kalibrointia arvioitiin Brier Scoren ja kalibrointikäyrien (Reliability Diagram) avulla (@fig-reliability). Platt-skaalaus tasoitti Ridge-luokittelijan ääriennusteet vastaamaan tasaisemmin toteutunutta kotivoitto-osuutta läpi koko ennustejakauman, kun taas kalibroimaton Sprint 1 Baseline LR heilahteli selvästi voimakkaammin eri kvantiililuokkien välillä. Koko käyrän lievä siirtymä ideaalidiagonaalin yläpuolelle selittyy kauden 2024--2025 loppujakson ($N = 366$) tavanomaista korkeammalla kotivoitto-osuudella (60,11 % vs. pitkän aikavälin ~54,5 %). Havainto vahvistaa aiemman kirjallisuuden tulokset marginaaliluokittelijoiden kalibroinnin tarpeellisuudesta @niculescu2005 @sklearn_calibration.

#figure(
  image("../images/reliability_diagram.png", width: 82%),
  caption: [Todennäköisyyksien kalibrointikäyrä (8 kvantiililuokkaa, kauden 2024--2025 testijoukko $N = 366$).],
) <fig-reliability>

Valmiin sovelluksen toiminnallisuutta testattiin terminaalikäyttöliittymän (`src/ascii_frontend.py`) kautta sekä interaktiivisesti että komentorivikomennoilla (`--list-gamedays`, `--predict`, `--compare`, `--refresh`). Järjestelmä latasi molemmat serialisoidut mallit alle sekunnissa, muodosti identtiset piirrematriisit kultatason taulusta ilman piirrevinoumaa ja tuotti luettavat ottelupäivän ennustetaulukot sekä liukuvan takaisintestausraportin (@fig-backtest-tui).

Tuoreimmalla paikallisella DuckDB-kannalla ajettu liukuva takaisintestaus (#box[`--compare 14`] ja #box[`--compare 30`], ks. @tbl-backtest) osoitti tuotantomallien käyttäytymisen käynnissä olevan kauden 2026--2027 otteluissa. Neljäntoista viimeisimmän pelatun ottelupäivän ikkunassa (24.11.--8.12.2026, $N = 111$ ottelua) XGBoost saavutti hieman korkeamman binäärisen osumatarkkuuden (59,5 % vs. 56,8 %), mutta Calibrated Ridge saavutti paremman todennäköisyyskalibroinnin sekä Log Lossissa (0,6763 vs. 0,6842) että Brier Scoressa (0,2416 vs. 0,2454). Mallit olivat samaa mieltä voittajasta 84,7 prosentissa otteluista (94/111), ja 17 erimielisessä `SPLIT`-ottelussa XGBoost osui oikeaan 10 kertaa ja Ridge 7 kertaa. Vastaava suunta toistui laajemmassa 30 ottelupäivän ikkunassa (7.11.--8.12.2026, $N = 231$), jossa XGBoostin tarkkuus oli 58,0 % (134/231) ja Ridgen 57,1 % (132/231), mutta Calibrated Ridge säilytti alhaisemman Log Lossin (0,6860 vs. 0,6913) ja Brier Scoren (0,2463 vs. 0,2488) yksimielisyyden ollessa 82,7 % (191/231; `SPLIT`-ottelut 40 kpl: Ridge 19/40, XGBoost 21/40).

#figure(
  table(
    columns: (auto, auto, auto, auto, auto, auto, auto),
    inset: 5.5pt,
    align: (left, left, right, right, right, right, right),
    table.header(
      [*Ikkuna*], [*Malli*], [*Ottelut*], [*Oikein*], [*Tarkkuus*], [*Log Loss*], [*Brier*],
    ),
    [14 pv (24.11.--8.12.2026)], [Calibrated Ridge], [111], [63], [56,8 %], [*0,6763*], [*0,2416*],
    [14 pv (24.11.--8.12.2026)], [XGBoost], [111], [66], [*59,5 %*], [0,6842], [0,2454],
    [30 pv (7.11.--8.12.2026)], [Calibrated Ridge], [231], [132], [57,1 %], [*0,6860*], [*0,2463*],
    [30 pv (7.11.--8.12.2026)], [XGBoost], [231], [134], [*58,0 %*], [0,6913], [0,2488],
  ),
  caption: [Terminaalikäyttöliittymän liukuvan takaisintestauksen (`--compare 14` ja `--compare 30`) tulokset kauden 2026--2027 tuoreimmilla ottelupäivillä.],
) <tbl-backtest>

#figure(
  image("../images/takaisintestaus.png", width: 85%),
  caption: [Terminaalikäyttöliittymän (`src/ascii_frontend.py --compare 14`) tuottama takaisintestausnäkymä aikaväliltä 24.11.--8.12.2026 ($N = 111$).],
) <fig-backtest-tui>
