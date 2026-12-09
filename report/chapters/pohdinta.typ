= Pohdinta

// Aikamuoto tässä luvussa:
// - IMPERFEKTI, kun katsotaan taaksepäin toteutettuun projektiin ("Projekti osoitti...").
// - PREESENS, kun tehdään yleisiä päätelmiä tai annetaan suosituksia tulevaan ("Jatkokehityksessä suositellaan...").

== Tulosten kriittinen arviointi ja suhde kirjallisuuteen

Projekti osoitti, että datavuodottomasti rakennettu ja huolellisesti regularisoitu koneoppimisjärjestelmä kykenee erottamaan NHL-otteluista todellista ennustesignaalia pelkän kotietu- ja sarjataulukkobaselinen ohi. Validointijaksolla saavutetut tulokset -- Calibrated Ridgen 59,46 prosentin tarkkuus (Log Loss 0,6673) ja XGBoostin 0,6657 Log Loss (ROC-AUC 0,6171) -- asettuivat täsmälleen aiemman tutkimuskirjallisuuden määrittelemään realistiseen 57--62 prosentin teoreettiseen haarukkaan @porela2024. Tulos vahvistaa käsitystä, ettei NHL:n kaltaisessa vähämaalisessa lajissa yli 65 prosentin kausikohtainen osumatarkkuus ole saavutettavissa ilman datavuotoa.

Menetelmällisesti työn arvokkain löydös liittyi piirteiden ja regularisoinnin rooliin korkean kohinan urheiludatassa. Vastoin arkijärkistä oletusta lyhyen aikavälin 5 ja 10 ottelun kuntopuntarit eivät parantaneet ennustekykyä, vaan $L_1$-Lasso nollasi ne kokonaan kohinana. Sen sijaan fyysistä kuormitusta mittaava seitsemän päivän otteluruuhka (`games_last_7_days_diff`) sekä pitkän aikavälin suorituskyky- ja laukaisuhallintapiirteet (kertyvät maalit, prior Corsi/Fenwick) osoittautuivat kestäviksi signaaleiksi. Havainto on linjassa jääkiekkoanalytiikan teorian kanssa, jossa lyhyen aikavälin maali- ja voittoputket palautuvat voimakkaasti kohti keskiarvoa @vollman2016 @leard2011.

Samoin havainto Platt-kalibroidun lineaarisen mallin tasaväkisyydestä XGBoost-puumallin kanssa on merkittävä käytännön tulos. Monimutkaisemmat puupohjaiset mallit eivät automaattisesti päihitä suoraviivaista $L_2$-regularisoitua mallia taulukkomuotoisessa urheiludatassa, jossa signaali-kohinasuhde on alhainen.

== Työn rajoitteet ja uhat validiteetille

Projektin aikana tunnistettiin neljä keskeistä rajoitetta, jotka vaikuttavat tulosten tulkintaan ja käytännön sovellettavuuteen:

+ *Konseptiajautuma ilman uudelleenkoulutusta:* Holdout-testijakson (N = 1~939) tarkkuuden lasku osoitti, ettei kiinteään katkaisupäivämäärään (30.11.2024) koulutettu malli säilytä suorituskykyään yli useiden uusien kausien. Tämä korostaa aikasarjakoneoppimisessa liukuvan koulutusikkunan (engl. _rolling retraining_) välttämättömyyttä.
+ *Puuttuvat pelaaja- ja maalivahtitiedot:* NHL:n julkisen rajapinnan rajoitteiden vuoksi aloittavia maalivahteja, loukkaantumisia ja kokoonpanomuutoksia ei saatu osaksi syötedataa. Jääkiekossa yksittäisen huippumaalivahdin ja varamaalivahdin välinen torjuntaero voi muuttaa ottelun todellista voittotodennäköisyyttä useita prosenttiyksiköitä.
+ *Epävirallisen rajapinnan riippuvuus ja skeemamuutokset:* Vaikka paikallinen DuckDB-tallennus suojasi olemassa olevaa historiadataa ja `bronze_ingestion.py` käytti uudelleenyrityksiä (`Retry`) sekä kohteliaita viiveitä, tulevien kausien automaattinen nouto on riippuvainen dokumentoimattomien NHL-endpointtien ja `cayenneExp`-kyselysyntaksin säilymisestä. Lisäksi lokalisoidut JSON-kentät ja organisaatioiden uudelleennimeämiset (kuten Utah Hockey Clubin muuttuminen Utah Mammothiksi) vaativat jatkuvaa skeemavalvontaa.
+ *DuckDB:n yhden kirjoittajan lukitus ja terminaalikäyttöliittymän rajallisuus:* Paikallinen tiedostopohjainen tietokanta sekä riippuvuusvapaa ASCII-terminaalikäyttöliittymä (`src/ascii_frontend.py`) toimivat erinomaisesti yksittäisen käyttäjän kehitys- ja demoympäristössä. Web-käyttöliittymään verrattuna terminaaliratkaisu rajoittaa kuitenkin visuaalista analytiikkaa (kuten joukkuekohtaisten trendien ja kalibrointikäyrien interaktiivista tarkastelua), edellyttää käyttäjältä paikallista Python/`uv`-ympäristöä eikä skaalaudu monen samanaikaisen käyttäjän verkkopalveluksi ilman erillistä tietokantapalvelinta.
+ *Mallien serialisoinnin alustariippuvuus:* Arviointivaiheessa havaittiin, että Python-pickleen perustuva `joblib`-tiedosto voi sisältää käyttöjärjestelmä- tai ympäristösidonnaista konfiguraatiotilaa (kuten `xgboost_model.joblib`-artefaktin latausvirhe eri alustojen välillä). Tuotantojärjestelmässä alustariippumattomat tallennusmuodot, kuten XGBoostin natiivi UBJSON/JSON-tallennus (`save_model`) tai ONNX, tarjoavat luotettavamman siirrettävyyden.

== Eettiset vaikutukset

Urheiluennustemallien kehittämiseen liittyy selkeä eettinen vastuu, sillä tällaisia työkaluja voidaan käyttää rahapelaamiseen ja vedonlyöntiin. Projektissa tämä riski otettiin huomioon esittämällä tulokset kalibroituina todennäköisyyksinä ja luottamusluokkina (`STRONG`, `LEAN`, `TOSS-UP`) varmojen "vihjeiden" sijaan, sekä dokumentoimalla avoimesti mallin rajallinen ennustetarkkuus (~55--59 %) ja rajoitteet. Yhdenkään vedonlyöntiyhtiön kertoimia tai rajapintoja ei integroitu järjestelmään. Avoimen ja epävarmuutta rehellisesti viestivän mallinnuksen katsotaan pikemminkin purkavan harhakäsityksiä urheilutulosten ennustettavuudesta kuin kannustavan uhkapelaamiseen.

== Jatkokehitysehdotukset

Projektin kokemusten ja virheanalyysin pohjalta järjestelmän jatkokehitykseen suositellaan seuraavia konkreettisia askelia:

+ *Liukuva uudelleenkoulutusputki (Rolling Window Retraining):* Konseptiajautuman torjumiseksi koulutusskripti kannattaa ajastaa kouluttamaan mallit automaattisesti uudelleen esimerkiksi kuukausittain (esim. GitHub Actions -työnkululla) hyödyntäen viimeisintä 2--3 kauden ikkunaa.
+ *Aloittavan maalivahdin ja loukkaantumisdatan integrointi:* Suurin yksittäinen tarkkuusparannus on saavutettavissa liittämällä otteluriville aloittavan maalivahdin rullaava torjuntaprosentti tai Goals Saved Above Expected (GSAx) -mittari.
+ *Elo-luokitus ja residual-oppiminen (`base_margin`):* Projektissa tutkittu FiveThirtyEight-tyylinen Elo-luokitusjärjestelmä suositellaan toteutettavaksi dynaamisena dbt- tai Python-piirteenä ja kytkettäväksi XGBoostin `base_margin`-perusennusteeksi, jolloin puumalli voi keskittyä oppimaan lepo- ja tyylieroista syntyvää jäännösvirhettä.
+ *Play-by-play-koordinaatteihin perustuva maaliodottama (xG):* Pitkällä aikavälillä Fenwick-proksien rinnalle voidaan rakentaa erillinen laukaustason xG-malli, joka huomioi laukaisuetäisyyden, -kulman ja paluukiekot @macdonald2012.
+ *Kevyt web-käyttöliittymä terminaaliratkaisun rinnalle:* Ennusteiden saavutettavuuden ja visuaalisen tulkittavuuden parantamiseksi terminaalikäyttöliittymän rinnalle suositellaan toteutettavaksi kevyt selainpohjainen kojelauta (esimerkiksi FastAPI-rajapinta tai Marimo/Streamlit-sovellus), jossa käyttäjä voi tarkastella kalibrointikäyriä, ottelupäivien todennäköisyyksiä ja mallien erimielisyyksiä graafisesti ilman paikallista kehitysympäristöä.

// Panu täydensi NHL API-, TUI vs. web-UI- ja serialisointihavainnot; TODO-laatikko poistettu lopullisesta raporttipohjasta.
