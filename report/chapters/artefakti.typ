= Artefakti

// Aikamuoto tässä luvussa:
// - PREESENS valmiin järjestelmän rakenteen ja toiminnan kuvauksessa ("Dataputki koostuu...").
// - IMPERFEKTI kehitysprosessin, vertailtujen vaihtoehtojen ja tehtyjen päätösten kuvauksessa ("Kokeiluissa verrattiin...").

Tässä luvussa kuvataan projektissa kehitetty NHL-ottelutulosten ennustusjärjestelmä. Järjestelmä muodostaa kokonaisvaltaisen dataputken ja koneoppimissovelluksen, joka yhdistää raakadatan noudon, datavuodottoman piirremuokkauksen, kahden tuotantomallin koulutuksen ja serialisoinnin sekä paikallisen terminaalikäyttöliittymän.

== Järjestelmän kokonaisarkkitehtuuri

Kehitetty artefakti noudattaa modulaarista arkkitehtuuria, jossa tiedonkeruu, tietovarastointi, mallien koulutus ja ennusteiden esittäminen on eriytetty toisistaan riippumattomiksi komponenteiksi. Ratkaisu mahdollistaa yksittäisten osien -- kuten piirrelaskennan tai koneoppimismallin -- päivittämisen ilman muutoksia muihin järjestelmän osiin.

Järjestelmän tietovirta etenee neljässä vaiheessa:
+ *Tiedonkeruu (`src/bronze_ingestion.py`):* Python-skripti noutaa otteluohjelmat, lopputulokset, kausitilastot ja 5 vs. 5 -laukaisuhallintatilastot NHL:n kahdesta julkisesta REST-rajapinnasta (`api-web.nhle.com/v1` ja `api.nhle.com/stats/rest/en`) ja tallentaa ne muuttumattomina paikallisen DuckDB-tietokannan (`data/warehouse/dev.duckdb`) Bronze-skeemaan.
+ *Medallion-muunnokset (`dbt_project/`):* dbt suorittaa SQL-pohjaiset puhdistus-, liitos- ja ikkunointimallit Bronze-tasolta Silver-tasolle ja edelleen koneoppimisvalmiiseen `gold.gold_games`-tauluun.
+ *Mallien koulutus ja serialisointi (`scripts/train_and_save_best_model.py`):* Tuotantokoulutusskripti lukee kultatason aineiston Polars-kirjastolla, jakaa aineiston kronologisesti, sovittaa esikäsittelyputken sekä valitut luokittelijat ja tallentaa mallit sekä arviointimetatiedot `artifacts/`-hakemistoon.
+ *Ennustusmoottori ja käyttöliittymä (`src/predictor.py`, `src/ascii_frontend.py`):* Ennustusmoduuli lataa serialisoidut mallit ja lukee ottelupäivien piirteet DuckDB:stä identtisellä esikäsittelylogiikalla. Terminaalikäyttöliittymä tarjoaa käyttäjälle valikot datan päivittämiseen, ottelupäivän ennustamiseen, mallien rinnakkaiseen vertailuun ja historialliseen takaisintestaukseen.

== Dataputki ja tiedon esikäsittely

=== Tiedonkeruu ja NHL:n julkisten rajapintojen rakenne

Projektin tiedonkeruu pohjautuu kahteen NHL:n julkiseen, avoimesti ilman API-avainta tai OAuth-tunnistautumista saavutettavaan REST-rajapintaan, jotka korvasivat syksyllä 2023 suljetun vanhan `statsapi.web.nhl.com`-rajapinnan (`notebooks/panu/nhl_api_exploration.py`). Otteluohjelmat, lopputulokset, sarjataulukot ja ottelutapahtumat noudetaan osoitteesta `https://api-web.nhle.com/v1/`, kun taas kausikohtaiset aggregoidut joukkue- ja edistyneet hallintatilastot haetaan osoitteesta `https://api.nhle.com/stats/rest/en/` käyttämällä `cayenneExp`-kyselysuodatinta. Rajapinnassa kauden tunnus (`SEASON_ID`) on kahdeksannumeroinen muotoa `<alkuvuosi><loppuvuosi>` (esimerkiksi `20242025`), ja yksittäinen ottelutunnus (`GAME_ID`, esimerkiksi `2023020001`) rakentuu kauden alkuvuodesta (4 numeroa), pelityypistä (`01` = harjoituskausi, `02` = runkosarja, `03` = pudotuspelit) sekä nelinumeroisesta juoksevasta ottelunumerosta.

Tuotantotiedonkeruu (`src/bronze_ingestion.py`) käyttää kolmea yksittäistä endpointia: (1) `team/summary` hakee runkosarjan joukkuetilastot ja määrittää dynaamisesti kauden joukkuelistan (varalla 33 joukkueen `ALL_TEAMS_FALLBACK`), (2) `team/percentages` hakee 5 vs. 5 -laukaisuhallinta- ja tuurimittarit (`satPct` eli Corsi, `usatPct` eli Fenwick sekä `shootingPlusSavePct5v5` eli PDO), ja (3) `club-schedule-season/{TEAM_ABBR}/{SEASON_ID}` noutaa kunkin joukkueen koko kauden otteluohjelman ja lopputulokset. Koska rajapinnat toimivat Cloudflare-välikerroksen takana eivätkä julkaise kiinteitä kutsurajoja, `requests.Session`-istuntoon liitettiin `Retry`-uudelleenyrityskäytäntö (`total=4`, eksponentiaalinen `backoff_factor=0.8` tilakoodeille `429, 500, 502, 503, 504`), eksplisiittinen `User-Agent`-otsake, 15 sekunnin aikakatkaisu sekä kohtelias `delay = 0.15` sekunnin viive kutsujen välissä. Koska joukkuekohtainen otteluohjelma palauttaa jokaisen pelin molemmille osapuolille, duplikaatit suodatetaan ensin Pythonissa `games_by_id`-sanakirjaan `game_id`-avaimella, minkä lisäksi DuckDB:n Bronze-taulujen pääavaimet (`PRIMARY KEY (game_id)` ja `(season, team_id)`), `INSERT OR REPLACE` -lataus sekä Silver-tason `ROW_NUMBER()`-deduplikointi takaavat idempotentit uudelleenajot.

=== Medallion-arkkitehtuurin toteutus dbt:llä ja DuckDB:llä

Projektin tiedonhallinnan ja esikäsittelyn perustaksi valittiin Medallion-arkkitehtuuri, joka jakaa datan kolmeen laadulliseen kerrokseen: pronssi (Bronze), hopea (Silver) ja kulta (Gold). Arkkitehtuuri on toteutettu `dbt-duckdb`-työkalulla yhdistettynä sulautettuun DuckDB-saraketietokantaan.

Kehitysvaiheessa arkkitehtuurivalintaa perusteltiin kolmella teknisellä edulla:
- *Laadunhallinnan eriyttäminen:* Raakadata säilyy muuttumattomana pronssitasolla, jolloin piirremuokkauslogiikkaa voidaan iteroida ja ajaa uudelleen sekunneissa ilman hitaita API-kutsuja.
- *Paikallinen OLAP-suorituskyky:* Sarakeorientoitunut DuckDB suorittaa raskaat ikkunafunktiot ja aggregoinnit ilman erillistä tietokantapalvelinta tai pilvi-infrastruktuuria. Koko 10 taulun Medallion-putken ajaminen kestää vain noin sekunnin.
- *Yhtenäinen totuuden lähde (Single Source of Truth):* Kaikki piirrelaskelmat on keskitetty versionhallittuihin SQL-malleihin, jolloin lineaaristen mallien, puumallien ja käyttöliittymän käyttämät piirteet pysyvät keskenään täysin yhdenmukaisina.

Kehityksen aikana havaittiin, että `dbt-duckdb` nimesi mukautetut skeemat oletuksena etuliitteellä (`main_silver`, `main_gold`). Ongelma ratkaistiin toteuttamalla mukautettu Jinja-makro `generate_schema_name.sql`, joka ohjaa taulut puhtaasti `bronze`-, `silver`- ja `gold`-skeemoihin.

=== Kerrosten rakenne ja tulosliput

Pronssitaso paketoi raakataulut (`bronze_games`, `bronze_team_stats`, `bronze_team_percentages`) muuttumattomiksi dbt-lähteiksi. Hopeatasolla data puhdistetaan, tyypitetään ja rikastetaan kuuden mallin kautta:
- `stg_games`, `stg_team_stats` ja `stg_team_percentages` muuntavat päivämäärät `DATE`-tyypiksi, poistavat duplikaatit ja standardoivat tulosliput.
- `silver_team_lineage` ratkaisee organisaatioiden siirtymiset ja nimenmuutokset synteettisellä jatkuvuusavaimella.
- `silver_team_metrics` yhdistää kausikohtaiset perustilastot sekä edistyneet hallintatilastot (Corsi, Fenwick, PDO) yhtenäiseksi joukkueprofiiliksi.
- `silver_games_enriched` suodattaa harjoitusottelut pois, laskee joukkuekohtaiset lepo-, rasitus- ja kuntopuntaripiirteet ikkunafunktioilla sekä liittää edellisen kauden perustasometriikat.

Koska NHL:n rajapinnasta saapuvien otteluiden tilakoodit vaihtelevat (`gameState: "FINAL"`, `"OFF"`, `"FUT"`), `stg_games`-mallissa muodostetaan yksiselitteiset tulosliput:
- `is_played` (`TRUE`/`FALSE`): Erottelee päättyneet ottelut tulevista otteluista ja estää puuttuvien tulosten vuotamisen opetusjoukkoon.
- `home_win` ja `away_win` (`1` tai `0`): Binääriset lopputulosmuuttujat, joista `home_win` toimii luokittelun ennustekohteena.
- `is_overtime`, `is_regulation`, `total_goals` ja `goal_diff`: Mahdollistavat varsinaisen peliajan ja jatkoaikaratkaisujen sekä maalierojen analysoinnin.

Harjoituskauden ottelut (`game_type = 1`) rajattiin hopeatasolla kokonaan pois, koska niissä peluutetaan kokeilukokoonpanoja ilman sarjapisteiden merkitystä ja niiden korrelaatio runkosarjamenestykseen on kirjallisuuden ja EDA-havaintojen perusteella heikko. Mallien koulutuksessa käytettiin ainoastaan runkosarjaotteluita (`game_type = 2`).

=== Datavuodon matemaattinen esto ja joukkuejatkuvuus (ARI $arrow.r$ UTA)

Aikasarjamallinnuksen kriittisin riski projektissa oli datavuoto. Ensimmäisissä prototyypeissä havaittiin kaksi potentiaalista vuotolähdettä: kuluvan kauden lopputilastojen käyttö sekä liukuvien keskiarvojen rajautuminen nykyiseen otteluun. Molemmat korjattiin hopeatasolla matemaattisesti tiukoilla SQL-rakenteilla.

Kaikki kuluvan kauden kertyvät ja liukuvat piirteet lasketaan `silver_games_enriched`-mallissa muuttamalla ottelut ensin joukkuenäkökulmaan (`UNION ALL` koti- ja vierasriveille) ja rajaamalla ikkunafunktiot päättymään tarkalleen yhtä ottelua ennen ennustettavaa peliä:

```sql
AVG(CASE WHEN is_played THEN goals_for END) OVER (
    PARTITION BY season, team_abbrev
    ORDER BY game_date, game_id
    ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
) AS in_season_goals_for_per_game
```

Määritys `ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING` (ja lyhyissä kuntopuntareissa `ROWS BETWEEN 5 PRECEDING AND 1 PRECEDING` sekä `10 PRECEDING AND 1 PRECEDING`) takaa, ettei ennustettavan ottelun oma rivi (`CURRENT ROW`) ole koskaan mukana piirteiden laskennassa. Samoin otteluruuhkaa kuvaavat lepopäivät (`days_rest`, kauden avausottelussa oletuksena 5 päivää) sekä niistä johdetut `is_b2b_home/away`-, `is_3_in_4`- ja `games_last_7_days`-rasituspiirteet lasketaan ainoastaan `LAG(game_date, k)`-funktioilla edeltävien ottelupäivämäärien perusteella.

Kausikohtaisten kokonaistilastojen (pisteprosentti, ylivoima- ja alivoimatehokkuus, laukaisumäärät sekä 5 vs. 5 Corsi-, Fenwick- ja PDO-arvot) aiheuttama vuotoriski eliminoitiin liittämällä otteluun ainoastaan *edellisen kauden* (`season - 10001`) joukkuemetriikat. Nämä ns. prior-piirteet ovat tiedossa jo ennen uuden kauden ensimmäistä ottelua, joten ne ratkaisevat samalla alkukauden kylmäkäynnistysongelman. Kauden 2021--2022 dataa käytettiin nimenomaan ns. burn-in-kautena kauden 2022--2023 prior-arvojen muodostamiseen.

Monikautisen aineiston jatkuvuutta vaaransi Arizona Coyotesin (virallinen `team_id = 53`) muutto Salt Lake Cityyn kaudelle 2024--2025, jolloin organisaatio jatkoi samalla pelaajarungolla ja valmennuksella nimellä Utah Hockey Club (ja kaudella 2025--2026 Utah Mammoth, `team_id = 59`). Ilman jatkuvuusmallinnusta Utahin ensimmäisen kauden kaikki prior-piirteet jäivät puuttuviksi (`NULL`). Ongelma ratkaistiin `silver_team_lineage`-mallilla, joka säilyttää viralliset tunnisteet koskemattomina raportointia varten mutta liittää molemmille tunnisteille yhteisen synteettisen `lineage_id`-avaimen (`53`). Vastaava normalisointi (`ARI -> UTA`) toteutettiin myös koneoppimisputken kategorisessa koodauksessa.

Kultatason lopputulos `gold.gold_games` kokoaa yhteen ottelumetatiedot, tulosliput, kylmäkäynnistysliput (`has_min_5_games`, `has_min_10_games`) sekä koti- ja vierasjoukkueiden väliset differentiaalipiirteet neljästä piirreryhmästä: rasitus- ja lepometriikat, kuluvan kauden kertyvä suorituskyky, lyhyen aikavälin 5 ja 10 ottelun kuntopuntarit sekä edellisen kauden perustasometriikat. Tuotantomalleissa käytettyjen syötepiirteiden luettelo on esitetty #link(<liite-piirteet>)[liitteessä 1].

=== Maaliodottaman (xG) arviointi ja proksimuuttujien valinta

Suunnitteluvaiheessa arvioitiin mahdollisuutta laskea ottelukohtainen maaliodottama (xG, engl. _Expected Goals_) suoraan NHL:n play-by-play-tapahtumalokeista, sillä aiempi tutkimus osoittaa laukaisulaadun ennustavan tulevia voittoja toteutuneita maaleja vakaammin @macdonald2012 @vollman2016. Koska NHL:n julkinen rajapinta ei tarjoa valmiita xG-arvoja, natiivi toteutus olisi vaatinut kymmenien tuhansien laukauskoordinaattien $(x, y)$, laukaisutyyppien ja rebound-aikavälien noutamista sekä erillisen laukaustason koneoppimismallin ylläpitoa.

Arkkitehtuurisen yksinkertaisuuden ja virheiden ketjuuntumisen välttämiseksi projektiryhmä päätti korvata natiivin xG-mallin suoraan API:sta saatavilla, tutkimuskirjallisuudessa validoiduilla proksimuuttujilla, jotka lasketaan kultatason tauluun:
- *Fenwick-prosentti (`prior_fenwick_diff`):* Blokkaamattomien 5 vs. 5 -laukausyritysten osuus, joka korreloi joukkuetasolla erittäin voimakkaasti ($r > 0","95$) maaliodottaman kanssa @macdonald2012 @vollman2016.
- *Corsi-prosentti (`prior_corsi_diff`):* Kaikkien 5 vs. 5 -laukausyritysten osuus (mukaan lukien blokatut laukaukset), joka kuvaa kiekonhallintaa ja hyökkäysalueen painetta @naturalstattrick_glossary.
- *PDO (`prior_pdo_diff`):* Joukkueen laukaisu- ja torjuntaprosentin summa tasakentällisin. Pitkällä aikavälillä PDO palautuu kohti arvoa 1~000 (100 %), joten poikkeavat arvot auttavat tunnistamaan ylisuorittamisen ja tuurivaihtelun @vollman2016.

Lopulliseen tuotantokoulutukseen sisällytettiin näistä `prior_corsi_diff` ja `prior_pdo_diff`, kun taas lähes täydellisesti Corsin kanssa korreloiva `prior_fenwick_diff` säilytettiin kultatasolla puupohjaisten mallien ja xG-proksien tutkimuskokeiluja varten multikollineaarisuuden rajaamiseksi.

== Koneoppimismallit, piirrevalinta ja suunnitteluvaihtoehdot

Mallinnusvaiheessa tutkittiin systemaattisesti kahta päämalliperhettä -- lineaarisia regularisoituja luokittelijoita sekä puupohjaisia malleja -- tavoitteena tunnistaa arkkitehtuuri, joka yleistyy parhaiten korkean kohinan urheiludatassa. Kaikkien mallien kohdemuuttujana toimi binäärinen kotivoitto (`home_win`). Tutkimusmuistioissa kokeiltiin malliperhekohtaisia piirrejoukkoja (lineaarisissa kokeiluissa 14 dynaamista piirrettä ja joukkueidentiteetit; puumallikokeiluissa kultatason numeeriset piirteet ilman joukkuenimiä), minkä jälkeen lopulliseen tuotantoputkeen vakioitiin yhteinen 19 numeerisen differentiaalipiirteen (mediaani-imputoitu ja $z$-standardoitu) sekä one-hot-koodattujen joukkueidentiteettien matriisi.

=== Lineaariset ja todennäköisyyspohjaiset mallit

Lineaaristen mallien tutkimuksessa (`notebooks/linear_and_probabilistic_models.py` ja `scripts/evaluate_linear_models.py`) rakennettiin kolme vertailukohtaa (naiivi kotietupriori, kuluvan kauden voittoprosenttiin perustuva sarjataulukkobaseline sekä Sprint 1:n pelkkiä joukkueidentiteettejä käyttävä logistinen regressio) ja verrattiin niitä neljään regularisoituun malliin: $L_2$-regularisoitu logistinen regressio (Ridge-sakko), $L_1$-regularisoitu logistinen regressio (Lasso-sakko) @tibshirani1996, ElasticNet @zou2005 sekä Platt-kalibroitu Ridge-luokittelija @hastie2009 @niculescu2005.

Kokeilut paljastivat merkittävän eron regularisointimenetelmien välillä:
- *$L_1$-Lasso-piirrekarsinta ($C = 0","05$):* Kauden 2024--2025 lineaarikokeiluissa Lasso toimi automaattisena piirrevalitsijana ja nollasi neljästätoista tutkitusta dynaamisesta piirteestä kaksitoista ($beta = 0","0000$). Vain kaksi piirrettä säilytti nollasta poikkeavan painon: seitsemän päivän otteluruuhka (`games_last_7_days_diff`, $beta = -0","0585$) ja kuluvan kauden kertyvä maalitahti (`in_season_goals_for_diff_per_game`, $beta = +0","0213$). Kaikki 5 ja 10 ottelun kuntopuntarit sekä yksittäiset lepopäivät (`rest_days_diff`) nollautuivat. Havainto tukee aiempaa tutkimusta: yksittäinen lepopäivä ei riitä kääntämään voittotodennäköisyyttä lineaarisesti @leard2011, mutta kumulatiivinen 3--4 ottelun viikkokuorma heikentää mitattavasti kotijoukkueen suorituskykyä. Samoin 5--10 ottelun kuntopuntarit sisältävät liikaa satunnaista vaihtelua.
- *$L_2$-kutistus ja Platt-kalibrointi:* Vaikka $L_1$-karsinta selkeytti piirteiden tulkintaa, $L_1$-malli jäi todennäköisyysennustamisessa $L_2$-malleja heikommaksi. Jääkiekossa ennuste-etu syntyy useiden heikkojen ja keskenään korreloivien signaalien ($r > 0","85$ kertyvien maali- ja voittoprosenttipiirteiden välillä) yhteisvaikutuksesta, jolloin $L_2$-sakko (Ridge) jakaa painot tasaisesti ilman liian aggressiivista karsintaa @hastie2009. Koska `RidgeClassifier` tuottaa raakoja päätösetäisyyksiä eikä suoria todennäköisyyksiä, malli kalibroitiin kolminkertaisella ristiinvalidoidulla Sigmoid- eli Platt-skaalauksella (`CalibratedClassifierCV`, `method="sigmoid"`, `cv=3`) @niculescu2005 @sklearn_calibration. Regularisointiparametri $alpha = 50$ valittiin validointijoukon Log Lossin minimoimiseksi.

=== Puupohjaiset mallit ja muut tutkitut lähestymistavat

Epälineaaristen vuorovaikutusten ja kynnysarvojen (esimerkiksi kovan otteluruuhkan ja suuren tasoeron yhteisvaikutuksen) mallintamiseksi tutkittiin viittä puupohjaista luokittelijaa: yksittäinen päätöspuu (`DecisionTreeClassifier`), satunnaismetsä (`RandomForestClassifier`), `HistGradientBoostingClassifier`, `XGBoost` @chen2016 ja `CatBoost`. Ylisovittamisen estämiseksi gradienttivahvistettujen puiden syvyys rajattiin matalaksi (`max_depth=3`, `n_estimators=100`, `learning_rate=0.05`).

- Puumalleista parhaiten suoriutui *XGBoost-malli*. Piirteiden tärkeysanalyysi osoittaa, että malli oppi parhaiten pitkän aikavälin muuttujista. Tärkeämpää oli nähdä kokonaissuorityskykyä (prior point percentage ja prior goal differential) kuin, lyhyen otannan rullaavia muuttujia (5 ja 10 ottelun rolling muuttujat). Tämä vahvistaa eksploratiivisen data-analyysimme tuloksia, että korkea satunnaisvaihtelu ja vähämaalisuus tuottavat tilastollista kohinaa lyhyen aikajänteen aikana @vollman2016 @porela2024.

- Top 10 piirteiden korrelaatiomatriisi osoitti multikollineaarisuutta. Rullaavien ja kumulatiivisten tilastojen väliset korrelaatiot olivat ilmeisiä (r = 0,7 - 0,9). Korkeat korrelaatiot aiheuttavat sen, että rinnakkaisten muuttujien kesken Gain arvo jakaantuu. Tämä ei kumminkaan tuo ongelmia puu- ja metsämallien ennustetarkkuuteen, koska ne laskevat jaot yksi piirre kerrallaan @geeksforgeeks2025.

#figure(
  image("../images/XGBoost correlation.png", width: 80%),
  caption: [
    XGBoost korrelaatiomatriisi
  ],
)

Projektissa tutkittiin kahta erillistä hypoteesiä, jotta oppisimme enemmän puumallien käyttäytymisestä NHL-datan kanssa.

Lisäsimme joukkueiden nimet kategorisena muuttujana HistGradienBoostin malliin numeeristen tilastojen lisäksi. Joukkueiden nimen lisääminen heikensi log lossia ja alensi ROC-AUC arvoa. Tämä johtuu korkean kardinaliteetin ongelmasta @scikitlearn2026categorical. 32 joukkueen jako rikkoi aineiston liian pieniin osajoukkoihin.

Alkukauden otteluista puuttuvat rullaavat tilastot, nämä korvattiin  yksittäiselle päätöspuulle yksinkertaisella sarjamediaanilla (SimpleImputer). Tätä tulosta vasten testasimme myös k-lähimmän naapurin menetelmää (KNNImputer). Vaikka KNN-menetelmä pyrkii etsimään tarkemmat puuttuvat arvot, ei tämä muutos tuonut muutosta validointituloksiin. Käyttämämme gradient boosting -algoritmit (kuten LightGBM ja XGBoost) osaavat täyttää puuttuvat arvot luonnostaan ilman erillistä imputointivaihetta @scikitlearn2026missing.

Projektissa tutkittiin myös FiveThirtyEight-mallin mukaista ELO-luokitusta @paine2021nhlelo, jossa kotiottelun voiton todennäköisyys määritetään seuraavasti:

$ E_("home") = 1 / (1 + 10^(-(R_("home") - R_("away") + H) / 400)) $

Pisteitä päivitetään jokaisen ottelun jälkeen kaavalla $R' = R + K (S - E)$ ja kausien välissä pisteet palautetaan osittain liigan keskiarvoon $R_("new") = 2/3 R_("old") + 1/3 dot 1500$. 

Tämän yhdistäminen jätettiin jatkokehitykseen, koska menetelmä vaatisi parametrien raskasta kalibrointia. Keskityimme suoriin ottelutilastoihin ja niiden avulla vertailimme eri puumallien tuloksia.

=== Tuotantomallien valinta ja serialisointiputki

Kokeilujen perusteella tuotantokäyttöön valittiin kaksi toisiaan täydentävää mallia, jotka koulutetaan ja tallennetaan toistettavasti skriptillä `scripts/train_and_save_best_model.py`:
+ *Calibrated Ridge Classifier ($alpha = 50$, Platt Sigmoid):* Järjestelmän ensisijainen tuotantomalli (`artifacts/best_model.joblib` ja `artifacts/calibrated_ridge_pipeline.joblib`), joka tarjoaa vakaan regularisoinnin ja hyvin kalibroidut todennäköisyydet.
+ *XGBoost Classifier (`max_depth=3`, `n_estimators=100`, `lr=0.05`):* Epälineaarinen rinnakkaismalli (`artifacts/xgboost_model.joblib`), joka kuluttaa täsmälleen samaa esikäsiteltyä piirrematriisia.

Esikäsittelyputki (`SimpleImputer`, `StandardScaler`, `OneHotEncoder` ja piirreluettelo `num_cols`) paketoidaan samaan `.joblib`-kokonaisuuteen kuin ensisijainen malli, mikä eliminoi koulutus- ja ennustusvaiheen välisen piirrevinouman (engl. _training-serving skew_). Vaikka $L_1$-Lasso-analyysi osoitti 5 ja 10 ottelun kuntopuntarien sekä yksittäisten lepopäivien kantavan heikkoa lineaarista signaalia, kaikki 19 vakioitua piirrettä säilytettiin jaetussa tuotantomatriisissa: voimakas $L_2$-regularisointi ($alpha = 50$) kutistaa kohinaisten piirteiden painot automaattisesti lähelle nollaa ilman kovaa karsintaa, ja yhtenäinen piirrematriisi mahdollistaa samalla sen, että rinnakkainen matalan syvyyden XGBoost-malli (`max_depth=3`) voi hyödyntää muuttujia epälineaarisissa kynnysarvovuorovaikutuksissa. Jokainen koulutusajo tallentaa myös koneellisesti luettavan `artifacts/model_metadata.json`-tiedoston, johon kirjataan otoskoot sekä validointi- ja testijoukkojen suorituskykymittarit (ks. #link(<liite-metatiedot>)[liite 2]).

== Ennustusmoottori ja terminaalikäyttöliittymä

Koneoppimismallien käytännön hyödyntämistä varten järjestelmään toteutettiin kevyt ennustusmoottori (`src/predictor.py`) sekä pelkällä Pythonin standardikirjastolla ja ANSI-värikoodeilla toteutettu terminaalikäyttöliittymä (`src/ascii_frontend.py`). Terminaalipohjainen ratkaisu valittiin raskaan web-sovelluskehyksen sijaan, jotta artefakti pysyy riippuvuuksiltaan kevyenä, käynnistyy välittömästi samassa `uv`-ympäristössä ja on ajettavissa sekä interaktiivisesti että komentoriviparametreilla (`--list-gamedays`, `--predict`, `--compare`, `--refresh`).

Ennustusmoottori toteuttaa seuraavat keskeiset toiminnot:
- *Tiedon tuoreuden ja lukitusten hallinta:* DuckDB-yhteys avataan kontekstinhallinnalla vain luku- tai päivityshetken ajaksi, mikä estää yhden kirjoittajan lukituskonfliktit `dbt run` -ajojen aikana.
- *Identtinen piirrematriisin muodostus:* `build_feature_matrix` soveltaa samaa `ARI -> UTA` -normalisointia, imputointia, skaalausta ja one-hot-koodausta kuin koulutusskripti.
- *Rinnakkainen mallivertailu (`predict_games_compare`):* Laskee samalle ottelupäivälle sekä Calibrated Ridgen että XGBoostin kotivoittotodennäköisyydet, muodostaa yksimielisen voittajaennusteen tai merkitsee mallien erimielisyyden (`SPLIT`) sekä luokittelee ennusteen varmuustason kolmeen luokkaan (`STRONG` ≥ 65 %, `LEAN` 55--65 %, `TOSS-UP` < 55 %).
- *Liukuva takaisintestaus (`backtest`):* Evaluoi molemmat tuotantomallit valitun viimeisimpien pelattujen ottelupäivien ikkunan ajalta (oletuksena 14 ottelupäivää) raportoiden tarkkuuden, Log Lossin, Brier Scoren sekä mallien yksimielisyysprosentin.

Käyttöliittymän *Setup*-näkymä orkestroi lisäksi koko päivitysketjun (Bronze-tiedonkeruu NHL API:sta + `dbt run` + kultatason eheystarkistus) yhdellä valinnalla, jolloin loppukäyttäjän ei tarvitse ajaa erillisiä komentoriviskriptejä.

#figure(
  image("../images/frontend.png", width: 100%),
  caption: [
    Ridge % sekä XGBoost % kertoo mallin varmuuden kotivoitosta. PICK kertoo ovatko mallit samaa mieltä.
  ],
)
