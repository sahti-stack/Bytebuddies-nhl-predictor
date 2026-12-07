#import "@preview/kamk-thesis:0.0.2" as template

// Single source of truth for the thesis language; reused by every render-* call below.
#let language = "fi"

#show: template.frontmatter.with(
  // Perustiedot (TODO: täydennetään koko nimet ennen lopullista palautusta)
  authors: ("Joni Helminen, Mitro Vaskela, Panu Eklund",),
  date: datetime.today(),
  language: language,
  cover-image: image("images/bytebuddies_cover.jpg", alt: "Bytebuddies-projektiryhmän logo"),
  // cover-image: false,

  // Suomenkieliset tiedot
  title: "NHL-ottelutulosten todennäköisyyspohjainen ennustaminen: datavuodoton Medallion-dataputki ja koneoppimismallien vertailu",
  degree-title: "Insinööri (AMK)",
  degree-programme: "Tieto- ja viestintätekniikka\nDatasta tekoälyyn",
  keywords-fi: (
    "koneoppiminen",
    "urheiluanalytiikka",
    "NHL",
    "todennäköisyyskalibrointi",
    "Medallion-arkkitehtuuri",
    "dbt",
    "DuckDB",
  ),
  abstract-fi: [
    Jääkiekko-otteluiden lopputulosten ennustaminen on haastava koneoppimisongelma lajin vähämaalisuuden ja korkean satunnaisvaihtelun vuoksi. Tässä projektiraportissa kuvataan Bytebuddies-projektiryhmän kehittämä päästä päähän -ennustusjärjestelmä NHL:n runkosarjaotteluiden kotivoittotodennäköisyyksien estimointiin. Työn keskeisenä tavoitteena oli selvittää, kykenevätkö datavuodottomasti rakennetut koneoppimismallit ylittämään pelkän kotietu- ja sarjataulukkobaselinen kalibroidussa todennäköisyysennustamisessa.

    Järjestelmä toteutettiin kolmikerroksisena Medallion-dataputkena (Bronze--Silver--Gold) käyttäen Pythonia, DuckDB-saraketietokantaa ja dbt-mallinnustyökalua. Aikasarjan eheys ja datavuodon esto varmistettiin SQL-ikkunafunktioilla sekä joukkuejatkuvuuden normalisoinnilla (Arizona Coyotesista Utah Hockey Clubiksi). Tutkimusvaiheessa vertailtiin lineaarisia regularisoituja malleja (L1-Lasso, L2-Ridge, ElasticNet, kalibroitu Ridge) sekä puupohjaisia malleja (päätöspuu, satunnaismetsä, HistGradientBoosting, XGBoost, CatBoost) tiukalla kronologisella opetus-, validointi- ja testijaolla.

    Validointijaksolla (1.12.2024--28.2.2025, N = 560) parhaat tuotantomallit -- Platt-kalibroitu Ridge-luokittelija (tarkkuus 59,46 %, Log Loss 0,6673, Brier Score 0,2377) ja XGBoost (tarkkuus 57,50 %, Log Loss 0,6657, Brier Score 0,2368) -- ylittivät selkeästi naiivin kotietubaselinen. Piirreanalyysi osoitti, että otteluruuhka ja pitkän aikavälin suorituskykymittarit kantavat ennustesignaalia, kun taas lyhyen aikavälin 5--10 ottelun kuntopuntarit sisältävät pääosin satunnaista kohinaa. Holdout-testijaksolla (N = 1~939) havaittiin odotettua konseptiajautumaa (tarkkuus 54,67--54,87 %), mikä korostaa uudelleenkoulutuksen sekä maalivahti- ja loukkaantumistietojen merkitystä jatkokehityksessä. Valmiit mallit integroitiin paikalliseen terminaalikäyttöliittymään rinnakkaista ennustamista ja takaisintestausta varten.
  ],

  // Englanninkieliset tiedot
  title-en: "Probabilistic Prediction of NHL Match Outcomes: A Leak-Free Medallion Data Pipeline and Machine Learning Model Benchmark",
  degree-title-en: "Bachelor of Engineering",
  degree-programme-en: "Information and Communication\nTechnology, From Data to AI",
  keywords-en: (
    "machine learning",
    "sports analytics",
    "NHL",
    "probability calibration",
    "Medallion architecture",
    "dbt",
    "DuckDB",
  ),
  abstract-en: [
    Predicting ice hockey match outcomes is a demanding machine learning problem due to low scoring rates and substantial stochastic variance. This project report describes an end-to-end prediction system developed by the Bytebuddies project team to estimate home-win probabilities in NHL regular-season games. The primary objective was to evaluate whether leak-free machine learning models outperform naive home-ice and standings baselines under proper probabilistic scoring rules.

    The system was implemented as a three-tier Medallion data pipeline (Bronze--Silver--Gold) using Python, DuckDB, and dbt. Temporal integrity and data-leakage prevention were enforced through lagged SQL window functions and franchise-lineage normalization (mapping Arizona Coyotes to Utah Hockey Club). During model development, regularized linear classifiers (L1 Lasso, L2 Ridge, ElasticNet, Calibrated Ridge) and tree-based ensembles (Decision Tree, Random Forest, HistGradientBoosting, XGBoost, CatBoost) were benchmarked using a strict chronological train, validation, and holdout split.

    On the validation set (Dec 2024--Feb 2025, N = 560), the two selected production models -- a Platt-calibrated Ridge classifier (59.46% accuracy, Log Loss 0.6673, Brier Score 0.2377) and XGBoost (57.50% accuracy, Log Loss 0.6657, Brier Score 0.2368) -- clearly outperformed the naive home-ice baseline. Feature selection revealed that 7-day schedule congestion and long-term performance differentials carry predictive signal, whereas 5- and 10-game rolling form metrics mostly reflect noise. On the extended holdout test set (N = 1,939), concept drift reduced accuracy to 54.67--54.87%, highlighting the need for periodic retraining and player-level injury and goaltender data. Both production models were integrated into a terminal user interface supporting side-by-side predictions and rolling backtesting.
  ],

  // Alkusanat (valinnainen)
  foreword: [
    Projektiryhmä kiittää Kajaanin ammattikorkeakoulun ohjaavia opettajia palautteesta ja ohjauksesta projektin eri sprinteissä.
  ],

  // Symboli- ja lyhenneluettelo
  symbols: (
    ("API", "Application Programming Interface, ohjelmointirajapinta"),
    ("B2B", "Back-to-back, peräkkäisinä päivinä pelattava ottelu"),
    ("Corsi", "Kaikkien 5 vs. 5 -laukausyritysten osuus (maalit, torjunnat, ohilaukaukset ja blokit)"),
    ("dbt", "Data Build Tool, SQL-pohjainen datan muunnos- ja testaustyökalu"),
    ("EDA", "Exploratory Data Analysis, eksploratiivinen data-analyysi"),
    ("Fenwick", "Blokkaamattomien 5 vs. 5 -laukausyritysten osuus (xG-proksi)"),
    ("ML", "Machine Learning, koneoppiminen"),
    ("NHL", "National Hockey League"),
    ("OLAP", "Online Analytical Processing, analyyttinen tietojenkäsittely"),
    ("PDO", "Laukaisu- ja torjuntaprosentin summa tasakentällisin (Sh% + Sv%)"),
    ("ROC-AUC", "Receiver Operating Characteristic -- Area Under the Curve"),
    ("xG", "Expected Goals, maaliodottama"),
  ),
)

/*
  Sallii pitkien taulukoiden jakautua siististi sivunvaihdon yli ilman rivien päällekkäisyyttä.
*/
#show figure.where(kind: table): set block(breakable: true)

/*
  Raportin rakenne noudattaa Johannessonin ja Perjonsin (2014) kehittämistutkimuksen
  raportointirakennetta (KAMK Projekti 2 -ohjeistus).
*/
#include "chapters/johdanto.typ"
#include "chapters/projektisuunnitelma.typ"
#include "chapters/artefakti.typ"
#include "chapters/arviointi.typ"
#include "chapters/pohdinta.typ"
#include "chapters/johtopaatokset.typ"

#template.render-ai-usage(
  language: language,
  tools: [
    Projektin aikana hyödynnettiin suuria kielimalleja (LLM-avustajia, kuten Gemini / Claude / GitHub Copilot -- täydennetään käytetyt tarkat työkalut ennen palautusta).
  ],
  usage: [
    Tekoälyä käytettiin projektin aikana ohjelmistokehityksen ja raportoinnin tukityökaluna: koodin ja SQL-kyselyiden refaktoroinnissa, virheilmoitusten selvittämisessä, yksikkö- ja dbt-testien suunnittelussa sekä raportin rakenteen, kieliasun ja akateemisen asiatyylin hiomisessa. Kaikki datan käsittelylogiikka, mallien koulutusajot, empiiriset tulokset, tieteellisten lähteiden tarkistus sekä lopulliset arkkitehtuuri- ja mallivalinnat suoritettiin ja varmennettiin projektiryhmän toimesta.
  ],
)

#template.render-bibliography(
  language: language,
  source: path("references.bib"),
)

// Arabic page numbers stop here; appendix pages carry their own "Liite N i/total" numbering.
#set page(numbering: none)

#let appendix-items = (
  (
    title: "Tuotantomallien koneoppimispiirteet (gold.gold_games)",
    content: include "appendices/liite_piirteet.typ",
  ),
  (
    title: "Tuotantomallien koulutusajon metatiedot ja tulosteet",
    content: include "appendices/liite_metatiedot.typ",
  ),
)

#template.render-appendices(language: language, items: appendix-items)
