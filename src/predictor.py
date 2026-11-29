"""Model loading, gold-layer access, and inference helpers for the ASCII frontend.

The production artifact ``artifacts/best_model.joblib`` is not a bare scikit-learn
estimator: it is a dict bundle produced by ``scripts/train_and_save_best_model.py``
with the keys ``calibrated_ridge``, ``imputer``, ``scaler``, ``encoder`` and
``num_cols``. Feature assembly must therefore mirror the training script exactly:

    numeric = scaler.transform(imputer.transform(df[num_cols]))
    teams   = encoder.transform([[home_abbrev, away_abbrev], ...])
    X       = np.hstack([numeric, teams])
    proba   = calibrated_ridge.predict_proba(X)[:, 1]
"""

from __future__ import annotations

import json
from contextlib import contextmanager
from pathlib import Path
from typing import Any, Iterator

import duckdb
import joblib
import numpy as np
import polars as pl

REPO_ROOT = Path(__file__).resolve().parents[1]
DB_PATH = REPO_ROOT / "data" / "warehouse" / "dev.duckdb"
MODEL_PATH = REPO_ROOT / "artifacts" / "best_model.joblib"
METADATA_PATH = REPO_ROOT / "artifacts" / "model_metadata.json"

# Franchise relocation mapping copied from scripts/train_and_save_best_model.py.
# The model was trained on normalized abbreviations, so inference must match.
FRANCHISE_MAP: dict[str, str] = {
    "ARI": "UTA",
}

TEAM_COLS = ["home_team_abbrev", "away_team_abbrev"]
GOLD_TABLE = "gold.gold_games"


class PredictorError(RuntimeError):
    """Raised when the model, database, or feature data is unavailable."""


@contextmanager
def connect(read_only: bool = True) -> Iterator[duckdb.DuckDBPyConnection]:
    """Open a DuckDB connection that is always closed afterwards.

    DuckDB allows only one writer at a time, so the frontend never keeps a
    connection open across long-running operations such as ``dbt run``.
    """
    try:
        con = duckdb.connect(str(DB_PATH), read_only=read_only)
    except duckdb.Error as exc:  # pragma: no cover - depends on the local file
        raise PredictorError(f"Cannot open DuckDB database {DB_PATH}: {exc}") from exc
    try:
        yield con
    finally:
        con.close()


def _gold_table_exists(con: duckdb.DuckDBPyConnection) -> bool:
    row = con.execute(
        """
        SELECT COUNT(*)
        FROM information_schema.tables
        WHERE table_schema = 'gold' AND table_name = 'gold_games'
        """
    ).fetchone()
    return bool(row and row[0])


def database_ready() -> bool:
    """Return True when the DuckDB file exists and gold.gold_games is queryable."""
    if not DB_PATH.is_file():
        return False
    try:
        with connect() as con:
            return _gold_table_exists(con)
    except Exception:
        return False


def require_database() -> None:
    """Raise a descriptive error if the feature store has not been built yet."""
    if not DB_PATH.is_file():
        raise PredictorError(
            f"DuckDB database not found: {DB_PATH}. Run Setup to ingest NHL data."
        )
    with connect() as con:
        if not _gold_table_exists(con):
            raise PredictorError(
                "gold.gold_games is missing. Run Setup (bronze ingestion + dbt run)."
            )


def load_model(path: Path | str = MODEL_PATH) -> dict[str, Any]:
    """Load the joblib feature pipeline bundle and validate its structure."""
    resolved = Path(path)
    if not resolved.is_file():
        raise PredictorError(f"Model artifact not found: {resolved}")

    bundle = joblib.load(resolved)
    if not isinstance(bundle, dict):
        raise PredictorError(
            f"Unexpected model artifact type {type(bundle).__name__} in {resolved}; "
            "expected the preprocessing bundle dict."
        )

    required = {"calibrated_ridge", "imputer", "scaler", "encoder", "num_cols"}
    missing = sorted(required.difference(bundle))
    if missing:
        raise PredictorError(
            f"Model bundle {resolved} is missing keys: {', '.join(missing)}"
        )
    return bundle


def model_summary(metadata_path: Path | str = METADATA_PATH) -> dict[str, Any]:
    """Read artifacts/model_metadata.json; returns an empty dict when absent."""
    resolved = Path(metadata_path)
    if not resolved.is_file():
        return {}
    with open(resolved, encoding="utf-8") as handle:
        return json.load(handle)


def list_recent_gamedays(limit: int = 14) -> list[dict[str, Any]]:
    """Return game days nearest to today (past and upcoming), closest first."""
    require_database()
    with connect() as con:
        rows = con.execute(
            f"""
            SELECT
                game_date,
                COUNT(*) AS games,
                SUM(CASE WHEN is_played THEN 1 ELSE 0 END) AS played
            FROM {GOLD_TABLE}
            WHERE game_date IS NOT NULL
            GROUP BY game_date
            ORDER BY ABS(game_date - CURRENT_DATE), game_date DESC
            LIMIT ?
            """,
            [limit],
        ).fetchall()

    gamedays: list[dict[str, Any]] = []
    for game_date, games, played in rows:
        games = int(games)
        played = int(played or 0)
        gamedays.append(
            {
                "date": str(game_date),
                "games": games,
                "played": played,
                "upcoming": games - played,
            }
        )
    return gamedays


def data_freshness() -> dict[str, str | None]:
    """Return the latest game date in gold and the latest bronze ingestion time."""
    freshness: dict[str, str | None] = {
        "latest_game_date": None,
        "latest_ingested_at": None,
    }
    if not DB_PATH.is_file():
        return freshness
    try:
        with connect() as con:
            latest_game = con.execute(
                f"SELECT MAX(game_date) FROM {GOLD_TABLE}"
            ).fetchone()
            if latest_game and latest_game[0] is not None:
                freshness["latest_game_date"] = str(latest_game[0])
            try:
                ingested = con.execute(
                    "SELECT MAX(ingested_at) FROM bronze.raw_games"
                ).fetchone()
            except duckdb.Error:
                ingested = None
            if ingested and ingested[0] is not None:
                freshness["latest_ingested_at"] = str(ingested[0])
    except (duckdb.Error, PredictorError):
        pass
    return freshness


def fetch_games_for_date(game_date: str) -> pl.DataFrame:
    """Fetch every gold row for a single game day (played and upcoming)."""
    require_database()
    with connect() as con:
        table = con.sql(
            f"""
            SELECT *
            FROM {GOLD_TABLE}
            WHERE game_date = CAST(? AS DATE)
            ORDER BY start_time_utc, game_id
            """,
            params=[game_date],
        ).to_arrow_table()
    return pl.from_arrow(table)


def build_feature_matrix(df: pl.DataFrame, bundle: dict[str, Any]) -> np.ndarray:
    """Reproduce the training-time feature matrix exactly."""
    num_cols = list(bundle["num_cols"])
    missing = [col for col in num_cols if col not in df.columns]
    if missing:
        raise PredictorError(
            "gold.gold_games is missing expected feature columns: "
            + ", ".join(missing)
        )

    numeric = df.select(
        [pl.col(col).cast(pl.Float64, strict=False) for col in num_cols]
    ).to_numpy()

    teams = [
        [FRANCHISE_MAP.get(str(value), str(value)) for value in row]
        for row in df.select(TEAM_COLS).to_numpy().tolist()
    ]
    encoded = bundle["encoder"].transform(np.asarray(teams, dtype=object))

    numeric = bundle["scaler"].transform(bundle["imputer"].transform(numeric))
    return np.hstack([numeric, encoded])


def predict_games(df: pl.DataFrame, bundle: dict[str, Any]) -> pl.DataFrame:
    """Attach home win probability, prediction pick, confidence and correctness."""
    if df.is_empty():
        return df.with_columns(
            [
                pl.Series("home_win_prob", [], dtype=pl.Float64),
                pl.Series("pick", [], dtype=pl.String),
                pl.Series("confidence", [], dtype=pl.Float64),
                pl.Series("actual_winner", [], dtype=pl.String),
                pl.Series("correct", [], dtype=pl.Boolean),
            ]
        )

    features = build_feature_matrix(df, bundle)
    probabilities = bundle["calibrated_ridge"].predict_proba(features)[:, 1]

    result = df.with_columns(
        pl.Series("home_win_prob", probabilities, dtype=pl.Float64)
    )
    result = result.with_columns(
        pl.when(pl.col("home_win_prob") >= 0.5)
        .then(pl.col("home_team_abbrev"))
        .otherwise(pl.col("away_team_abbrev"))
        .alias("pick")
    )
    result = result.with_columns(
        [
            pl.max_horizontal(
                pl.col("home_win_prob"), pl.lit(1.0) - pl.col("home_win_prob")
            ).alias("confidence"),
            pl.when(pl.col("is_played") & pl.col("home_win").is_not_null())
            .then(
                pl.when(pl.col("home_win") == 1)
                .then(pl.col("home_team_abbrev"))
                .otherwise(pl.col("away_team_abbrev"))
            )
            .otherwise(None)
            .alias("actual_winner"),
        ]
    )
    return result.with_columns(
        pl.when(pl.col("actual_winner").is_not_null())
        .then(pl.col("pick") == pl.col("actual_winner"))
        .otherwise(None)
        .alias("correct")
    )
