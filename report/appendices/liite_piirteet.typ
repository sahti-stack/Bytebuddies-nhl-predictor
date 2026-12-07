#metadata("liite-1") <liite-piirteet>
Tähän liitteeseen on koottu tuotantomallien koulutuksessa ja ennustamisessa (`scripts/train_and_save_best_model.py` ja `src/predictor.py`) käytetyt kultatason (`gold.gold_games`) numeeriset differentiaalipiirteet (koti miinus vieras) sekä kategoriset joukkuemuuttujat.

#show figure.where(kind: table): set block(breakable: true)
#show table: set text(size: 8.5pt)
#show table: set par(leading: 0.55em, justify: false)

#figure(
  table(
    columns: (auto, auto, 1fr),
    inset: 4.5pt,
    align: (left, left, left),
    table.header(repeat: true, [*Piirteen nimi*], [*Ryhmä*], [*Määritelmä ja laskentatapa*]),
    [`rest_days_diff`], [Rasitus], [Koti- ja vierasjoukkueen lepopäivien erotus edellisestä ottelusta (`LAG`).],
    [`is_b2b_diff`], [Rasitus], [Peräkkäisten pelipäivien (back-to-back) indikaattorien erotus.],
    [`is_3_in_4_diff`], [Rasitus], [Otteluruuhka: kolmas peli neljään päivään -indikaattorien erotus.],
    [`games_last_7_days_diff`], [Rasitus], [Edellisten 7 kalenteripäivän aikana pelattujen otteluiden määrän erotus.],
    [`prior_point_pct_diff`], [Prior-kausi], [Edellisen kauden runkosarjan pisteprosentin erotus (liitetty `lineage_id`:llä).],
    [`prior_corsi_diff`], [Prior-kausi], [Edellisen kauden 5 vs. 5 Corsi-prosentin erotus (kaikki laukausyritykset).],
    [`prior_special_teams_diff`], [Prior-kausi], [Edellisen kauden erikoistilannesumman (YV% + AV%) erotus.],
    [`prior_shots_diff_per_game`], [Prior-kausi], [Edellisen kauden ottelukohtaisten maalia kohti suuntautuneiden laukausten erotus.],
    [`prior_pdo_diff`], [Prior-kausi], [Edellisen kauden 5 vs. 5 PDO-arvon (Sh% + Sv%) erotus.],
    [`in_season_win_pct_diff`], [Kuluva kausi], [Kertyvän voittoprosentin erotus ennen ottelua (`UNBOUNDED PRECEDING` -- `1 PRECEDING`).],
    [`in_season_goals_for_diff_per_game`], [Kuluva kausi], [Kertyvien tehtyjen maalien ottelukeskiarvon erotus ennen ottelua.],
    [`in_season_goals_against_diff_per_game`], [Kuluva kausi], [Kertyvien päästettyjen maalien ottelukeskiarvon erotus ennen ottelua.],
    [`in_season_goal_diff_per_game_diff`], [Kuluva kausi], [Kertyvän ottelukohtaisen maalieron erotus ennen ottelua.],
    [`win_pct_diff_5`], [Kuntopuntari], [Viiden edellisen ottelun liukuvan voittoprosentin erotus.],
    [`goals_for_diff_5`], [Kuntopuntari], [Viiden edellisen ottelun tehtyjen maalien keskiarvon erotus.],
    [`goals_against_diff_5`], [Kuntopuntari], [Viiden edellisen ottelun päästettyjen maalien keskiarvon erotus.],
    [`win_pct_diff_10`], [Kuntopuntari], [Kymmenen edellisen ottelun liukuvan voittoprosentin erotus.],
    [`goals_for_diff_10`], [Kuntopuntari], [Kymmenen edellisen ottelun tehtyjen maalien keskiarvon erotus.],
    [`goals_against_diff_10`], [Kuntopuntari], [Kymmenen edellisen ottelun päästettyjen maalien keskiarvon erotus.],
    [`home_team_abbrev`, `away_team_abbrev`], [Identiteetti], [One-hot-koodatut joukkuelyhenteet normalisoinnilla `ARI -> UTA`.],
  ),
  caption: [Tuotantomalleissa käytetyt syötepiirteet ja niiden ryhmittely.],
)

Tuotantopiirteiden lisäksi `gold.gold_games`-taulu sisältää tutkimuskokeiluissa (`Tree_based_models.py`, `evaluate_xgoals_models.py`) käytettyjä apusarakkeita:
- Edistyneet proksit ja rajoitetut lepopäivät: `prior_fenwick_diff`, `rest_days_capped_diff`
- Otteluohjelman epätasapainoliput: `is_rested_vs_tired`, `is_tired_vs_rested`
- Kylmäkäynnistysliput ja joukkuekohtaiset sarakkeet: `has_min_5_games`, `has_min_10_games` sekä erilliset koti- ja vierasmetriikat.
