= Projektisuunnitelma

// Aikamuoto tässä luvussa: IMPERFEKTI ("Vaatimukset kerättiin...", "Projekti toteutettiin...").
// Kertoja: passiivi tai kolmas persoona ("projektiryhmä").
// Rakenne noudattaa KAMK:n Projektiopinnot 2 -projektisuunnitelmapohjaa ja kattaa samalla
// Johannessonin ja Perjonsin (2014) luvut Menetelmä sekä Ongelma ja vaatimukset.

Tässä luvussa esiteltiin projektin määrittely, ongelma-analyysi ja vaatimukset, toteutus- ja arviointimenetelmät, aikataulu, resurssit ja viestintä sekä riskienhallinta.

== Projektin määrittely

=== Ongelma-analyysi ja tavoitteet

Projektin tavoitteena oli suunnitella, toteuttaa ja arvioida toistettava ja datavuodoton koneoppimisjärjestelmä NHL:n runkosarjaotteluiden kotivoittotodennäköisyyksien ennustamiseen julkisten NHL-rajapintojen avulla. Projektin alkuvaiheessa suoritettiin eksploratiivinen data-analyysi (EDA) ja ongelma-analyysi NHL-otteludatan ominaispiirteistä. Analyysissä tunnistettiin neljä juurisyytä, joiden vuoksi NHL-otteluiden ennustaminen on menetelmällisesti haastavaa:

+ *Korkea satunnaisvaihtelu ja vähämaalisuus:* Jääkiekko-otteluissa tehdään keskimäärin noin 6,0--6,4 maalia ottelua kohden, jolloin yksittäisen ottelun tai 5--10 ottelun otannan lopputuloksiin vaikuttaa voimakkaasti tilastollinen kohina, kuten laukaisu- ja torjuntaprosenttien lyhytaikaiset poikkeamat @vollman2016 @porela2024.
+ *Kotietuharha (luokkien epätasapaino):* Modernissa NHL:ssä kotijoukkue voittaa historiallisesti noin 54,5 prosenttia otteluista @swartz2014. Jos mallia arvioitiin pelkällä luokittelutarkkuudella, jatkuva kotivoiton ennustaminen tuotti näennäisesti korkean tuloksen ilman todellista erottelukykyä.
+ *Aikasarjadatan vuotoriski (Data Leakage):* NHL:n tilastorajapinnat palauttavat joukkueiden kausitilastot koko kauden yli aggregoituina loppuarvoina. Tällaisten tilastojen suora yhdistäminen saman kauden otteluriveihin olisi vuotanut tulevaisuuden tietoa opetusdataan ja vääristänyt arviointituloksia.
+ *Rakenteelliset puutteet ja organisaatiomuutokset:* Julkisesta NHL-rajapinnasta puuttuivat ennakkotiedot pelaajien loukkaantumisista ja aloittavista maalivahdeista. Lisäksi Arizona Coyotesin (ARI) siirtyminen Utah Hockey Clubiksi (UTA) kaudelle 2024--2025 katkaisi joukkueen tilastohistorian ilman erillistä jatkuvuusmallinnusta.

=== Vaatimukset

Ongelma-analyysin pohjalta artefaktille määriteltiin konkreettiset toiminnalliset ja laadulliset vaatimukset, jotka on koottu taulukkoon @tbl-requirements.

#figure(
  table(
    columns: (auto, auto, 1fr),
    inset: 7pt,
    align: (left, left, left),
    table.header([*Tunnus*], [*Tyyppi*], [*Vaatimuksen kuvaus*]),
    [V1], [Toiminnallinen], [Järjestelmä noutaa NHL:n ottelu-, kausitilasto- ja edistyneet hallintatilastot (Corsi, Fenwick, PDO) automaattisesti paikalliseen DuckDB-tietokantaan.],
    [V2], [Toiminnallinen], [Dataputki muuntaa raakadatan Medallion-kerrosten (Bronze--Silver--Gold) kautta koneoppimisvalmiiksi tauluksi ilman tulevaisuuden datavuotoa.],
    [V3], [Toiminnallinen], [Järjestelmä ennustaa runkosarjaotteluiden kotivoittotodennäköisyydet vähintään kahdella vertailtavalla koneoppimismallilla ja tallentaa mallit toistettavasti levyartefakteiksi.],
    [V4], [Toiminnallinen], [Loppukäyttäjä voi päivittää datan, tarkastella ottelupäivien ennusteita ja ajaa historiallisen takaisintestauksen paikallisessa käyttöliittymässä.],
    [V5], [Laadullinen], [Koneoppimismallien on ylitettävä naiivi kotietubaseline kalibroidun todennäköisyystappion (Log Loss ja Brier Score) mittareilla tiukalla aikasarjajaolla.],
    [V6], [Laadullinen], [Dataputken eheys varmistetaan automaattisilla dbt-skeema- ja datatesteillä, ja koko putken on oltava ajettavissa paikallisesti ilman pilvipalvelimia.],
  ),
  caption: [Ongelma-analyysin pohjalta artefaktille asetetut keskeiset vaatimukset.],
) <tbl-requirements>

=== Eettiset näkökulmat

Projektin eettiset näkökulmat huomioitiin jo suunnitteluvaiheessa. Koska urheilutuloksia ennustavat mallit kytkeytyvät julkisessa keskustelussa helposti rahapelaamiseen, projektiryhmä rajasi projektin tiukasti opetukselliseksi ja tieteelliseksi koneoppimiskokeiluksi. Järjestelmään ei integroitu vedonlyöntikertoimia eikä vedonlyöntipalveluita, ja tuotoksen rajoitteet sekä todennäköisyysarvioiden epävarmuus päätettiin dokumentoida läpinäkyvästi. Lisäksi kaikki data noudettiin julkisista rajapinnoista ilman henkilötietoja, ja kutsuja rajoitettiin kohteliailla viiveillä palvelinrasituksen välttämiseksi.

== Aikataulu ja toteutus

=== Kehitys- ja arviointimenetelmät

Projekti toteutettiin kehittämistutkimusta (engl. _Design Science Research_) mukailevalla iteratiivisella lähestymistavalla, jossa uutta ohjelmisto- ja koneoppimisartefaktia kehitettiin ja arvioitiin syklisesti suhteessa määriteltyyn käytännön ongelmaan @johannesson2014. Työskentely jakautui neljään päävaiheeseen: (1) ongelman ja datalähteiden rajojen tunnistamiseen, (2) tavoitteiden ja arviointikriteerien asettamiseen, (3) artefaktin inkrementaaliseen toteuttamiseen sekä (4) artefaktin empiiriseen arviointiin aikasarjadatalla.

Teknologiapinon valinnassa painotettiin toistettavuutta, paikallista suorituskykyä ja tiimin aiempaa osaamista. Python-ympäristön ja riippuvuuksien hallintaan valittiin `uv`-työkalu, datan tutkimiseen reaktiiviset Marimo-muistiot, tiedon esikäsittelyyn `dbt-duckdb` yhdistettynä paikalliseen DuckDB-saraketietokantaan ja taulukkolaskentaan Polars-kirjasto. Koneoppimismallien toteutukseen hyödynnettiin `scikit-learn`-, `xgboost`- ja `catboost`-kirjastoja. Raportointi toteutettiin Typst-ladontajärjestelmällä KAMK:n virallista mallipohjaa käyttäen.

Artefaktin toimivuuden arviointi suunniteltiin kolmitasoiseksi: dataputken tekninen eheys todennettiin automaattisilla dbt-skeema- ja datatesteillä, koneoppimismallien yleistymiskyky arvioitiin kronologisella opetus-, validointi- ja holdout-jaolla todennäköisyysmittareita (Log Loss, Brier Score, ROC-AUC) käyttäen, ja valmiin sovelluksen toimivuus varmistettiin terminaalikäyttöliittymän ottelupäiväennusteilla sekä liukuvalla takaisintestauksella.

=== Aikataulu ja toteutuneet sprintit

Projektin kokonaisaikataulu rakennettiin kurssin välitavoitteiden ympärille: projektisuunnitelman esitys pidettiin 2.11.2026, ensimmäinen sprinttiesitys 16.11.2026, toinen sprinttiesitys 30.11.2026, loppuesitys ajoitettiin päivämäärälle 14.12.2026 ja lopullisten palautusten määräajaksi asetettiin 31.12.2026.

Kehitystyö organisoitiin Scrum-viitekehyksen mukaisesti kuuteen viikon mittaiseen sprinttiin:
- *Sprint 0 (29.10.--4.11.):* Kehitysympäristön (`uv`, DuckDB, dbt, Marimo, Typst), Jira-työtilan ja projektisuunnitelman valmistelu sekä datalähteiden alustava kartoitus.
- *Sprint 1 (5.11.--11.11.):* NHL API -rajapintojen tutkiminen, Bronze-tiedonkeruun toteutus, ensimmäinen eksploratiivinen data-analyysi sekä ensimmäinen joukkueidentiteetteihin perustuva baseline-malli.
- *Sprint 2 (12.11.--18.11.):* Medallion-dataputken (Bronze--Silver--Gold) viimeistely, harjoituskauden otteluiden suodatus, datavuodon poisto prior-kausien ja ikkunafunktioiden avulla sekä `silver_team_lineage`-jatkuvuusmallin toteutus.
- *Sprint 3 (19.11.--25.11.):* Laaja mallinnus- ja vertailuvaihe: lineaaristen ja todennäköisyyspohjaisten mallien, puupohjaisten mallien sekä Elo-luokituksen tutkimus, L1/Gain-piirreanalyysi ja tuotantomallien koulutus- ja serialisointiskriptin toteutus.
- *Sprint 4 (26.11.--2.12.):* Ennustusmoottorin (`src/predictor.py`) ja rinnakkaista mallivertailua tukevan ASCII-terminaalikäyttöliittymän (`src/ascii_frontend.py`) toteutus.
- *Sprint 5 (3.12.--9.12.):* Järjestelmän kokonaistestaus, tulosten dokumentointi, loppuraportin kirjoittaminen ja loppuesityksen valmistelu.

== Resurssit ja viestintä

Projektiryhmä koostui kolmesta tieto- ja viestintätekniikan insinööriopiskelijasta. Henkilöresurssiksi määriteltiin viiden opintopisteen kurssilaajuuden mukaisesti 135 tuntia opiskelijaa kohden (minimivaatimus 70 prosenttia eli noin 95 tuntia).

Sprintit alkoivat torstaisin ja päättyivät keskiviikkoisin sprinttikatselmointiin, retrospektiiviin sekä uuden sprintin suunnitteluun. Projektin tilannetta seurattiin säännöllisissä viikkopalavereissa (vähintään maanantaisin). Tehtävien ja työjonon (backlog) hallintaan käytettiin Jira-projektinhallintatyökalua, päivittäinen viestintä keskitettiin projektille perustetulle Discord-kanavalle, ja kaikki lähdekoodi, SQL-mallit, tutkimusmuistiot sekä raporttidokumentaatio versionhallittiin yhteisessä Git-repositoriossa.

== Riskienhallinta

Suunnitteluvaiheessa tunnistettiin kuusi keskeistä projektiriskiä, joille määriteltiin ennakoivat hallintakeinot. Taulukko @tbl-risks tiivistää tunnistetut riskit sekä niiden toteutetut hallintatoimenpiteet projektin aikana.

#figure(
  table(
    columns: (auto, 1fr, 1fr),
    inset: 7pt,
    align: (left, left, left),
    table.header([*Riski*], [*Kuvaus ja vaikutus*], [*Toteutettu hallintakeino*]),
    [API-riski], [NHL:n julkinen rajapinta on dokumentoimaton ja voi muuttua tai sulkeutua (kuten vanha `statsapi` vuonna 2023).], [Kaikki noudettu raakadata tallennettiin pysyvästi paikalliseen DuckDB-tietokantaan Bronze-kerrokseen heti ensimmäisen haun yhteydessä.],
    [Puuttuva pelaajadata], [Rajapinnasta puuttuivat ennakkotiedot loukkaantumisista ja aloittavista maalivahdeista.], [Rajoite dokumentoitiin avoimesti ja sen vaikutus analysoitiin tulosten virheanalyysissä ilman harhaanjohtavia oletuksia.],
    [Ylisovittaminen ja datavuoto], [Malli voi oppia ulkoa yhden kauden kohinan tai saada piirteissä tietoa tulevaisuudesta.], [Käytettiin tiukkaa kronologista aikasarjajakoa, `ROWS ... AND 1 PRECEDING` -ikkunointia, prior-kauden metriikoita ja $L_1$/$L_2$-regularisointia.],
    [Kotietuharha], [Kotijoukkueen ~54,5 prosentin voitto-osuus vääristää pelkän tarkkuusmittarin tulkintaa.], [Ensisijaisiksi arviointimittareiksi valittiin Log Loss, Brier Score ja ROC-AUC, ja malleja verrattiin suoraan naiiviin kotietubaselineen.],
    [Laajuuden kasvu], [Koneoppimisprojektissa uusien piirteiden ja mallien kokeilut voivat viivästyttää toimitusta.], [Uudet ideat (esim. natiivi PBP-koordinaattien xG ja Elo-toteutus) kirjattiin backlogiin ja priorisoitiin Jira-sprinttisuunnittelussa.],
    [Eettinen väärinkäyttö], [Otteluennusteita voidaan virheellisesti tulkita vedonlyöntisuosituksiksi.], [Sovellus ja raportti rajattiin oppimisprojektiksi ilman vedonlyönti-integraatioita, ja tulokset esitettiin epävarmuutta kuvaavina todennäköisyyksinä.],
  ),
  caption: [Projektin keskeiset tunnistetut riskit ja niiden toteutetut hallintakeinot.],
) <tbl-risks>
