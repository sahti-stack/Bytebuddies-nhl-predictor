"""Model loading, gold-layer access, and inference helpers for the ASCII frontend.

Two production artifacts ship with the project and share one feature matrix, so
they can be scored side by side:

* ``artifacts/best_model.joblib`` - dict bundle produced by
  ``scripts/train_and_save_best_model.py`` with the keys ``calibrated_ridge``,
  ``imputer``, ``scaler``, ``encoder`` and ``num_cols``.
* ``artifacts/xgboost_model.joblib`` - a bare ``XGBClassifier`` trained on the
  matrix produced by that same bundle.

Feature assembly must therefore mirror the training script exactly:

    numeric = scaler.transform(imputer.transform(df[num_cols]))
    teams   = encoder.transform([[home_abbrev, away_abbrev], ...])
    X       = np.hstack([numeric, teams])
    proba   = estimator.predict_proba(X)[:, 1]
"""

from __future__ import annotations

import json
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Iterator, Sequence

import duckdb
import joblib
import numpy as np
import polars as pl

REPO_ROOT = Path(__file__).resolve().parents[1]
DB_PATH = REPO_ROOT / "data" / "warehouse" / "dev.duckdb"
MODEL_PATH = REPO_ROOT / "artifacts" / "best_model.joblib"
RIDGE_PIPELINE_PATH = REPO_ROOT / "artifacts" / "calibrated_ridge_pipeline.joblib"
XGBOOST_PATH = REPO_ROOT / "artifacts" / "xgboost_model.joblib"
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


@dataclass(frozen=True)
class ModelSpec:
    """Static description of one shipped model artifact."""

    key: str
    label: str
    path: Path
    member: str | None  # key inside the preprocessing bundle, None for bare estimators
    metrics_key: str  # key in artifacts/model_metadata.json


@dataclass(frozen=True)
class LoadedModel:
    """A model artifact together with the preprocessing bundle it was trained on."""

    spec: ModelSpec
    bundle: dict[str, Any]
    estimator: Any

    @property
    def key(self) -> str:
        return self.spec.key

    @property
    def label(self) -> str:
        return self.spec.label


MODEL_SPECS: tuple[ModelSpec, ...] = (
    ModelSpec(
        key="ridge",
        label="Ridge",
        path=MODEL_PATH,
        member="calibrated_ridge",
        metrics_key="calibrated_ridge_metrics",
    ),
    ModelSpec(
        key="xgboost",
        label="XGBoost",
        path=XGBOOST_PATH,
        member=None,
        metrics_key="xgboost_metrics",
    ),
)


def available_models() -> list[ModelSpec]:
    """Return the specs whose artifact files exist, in display order."""
    return [spec for spec in MODEL_SPECS if spec.path.is_file()]


def _bundle_path() -> Path:
    """Locate the preprocessing bundle shared by both models."""
    for candidate in (MODEL_PATH, RIDGE_PIPELINE_PATH):
        if candidate.is_file():
            return candidate
    raise PredictorError(
        "Preprocessing bundle not found. Expected one of: "
        f"{MODEL_PATH}, {RIDGE_PIPELINE_PATH}"
    )


def load_models(keys: Sequence[str] | None = None) -> dict[str, LoadedModel]:
    """Load the requested models (default: every artifact present on disk).

    The preprocessing bundle is loaded once because every model consumes the same
    feature matrix; only the estimator differs.
    """
    specs = {spec.key: spec for spec in MODEL_SPECS}
    selected = list(keys) if keys else [spec.key for spec in available_models()]
    if not selected:
        raise PredictorError(
            "No model artifacts found. Expected artifacts/best_model.joblib "
            "and/or artifacts/xgboost_model.joblib."
        )

    unknown = [key for key in selected if key not in specs]
    if unknown:
        raise PredictorError(
            f"Unknown model key(s): {', '.join(unknown)}. "
            f"Choose from: {', '.join(specs)}."
        )

    bundle = load_model(_bundle_path())
    models: dict[str, LoadedModel] = {}
    for key in selected:
        spec = specs[key]
        if not spec.path.is_file():
            raise PredictorError(f"Model artifact not found: {spec.path}")
        if spec.member is None:
            estimator = joblib.load(spec.path)
        else:
            estimator = bundle[spec.member]
        models[key] = LoadedModel(spec=spec, bundle=bundle, estimator=estimator)
    return models


def model_metrics(summary: dict[str, Any], key: str) -> dict[str, Any]:
    """Return the validation/test metrics block recorded for one model key."""
    spec = next((item for item in MODEL_SPECS if item.key == key), None)
    if spec is None:
        return {}
    return summary.get(spec.metrics_key, {}) if summary else {}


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


def fetch_backtest_games(days: int = 14) -> pl.DataFrame:
    """Fetch every played regular-season game from the latest ``days`` game days."""
    require_database()
    with connect() as con:
        try:
            table = con.sql(
                f"""
                SELECT *
                FROM {GOLD_TABLE}
                WHERE is_played
                  AND game_type = 2
                  AND game_date <= CURRENT_DATE
                  AND game_date IN (
                      SELECT game_date
                      FROM (
                          SELECT DISTINCT game_date
                          FROM {GOLD_TABLE}
                          WHERE is_played
                            AND game_type = 2
                            AND game_date <= CURRENT_DATE
                          ORDER BY game_date DESC
                          LIMIT ?
                      )
                  )
                ORDER BY game_date, start_time_utc, game_id
                """,
                params=[int(days)],
            ).to_arrow_table()
        except duckdb.Error as exc:
            raise PredictorError(f"Could not read backtest rows: {exc}") from exc
    return pl.from_arrow(table)


def _actual_winner_expr() -> pl.Expr:
    """Polars expression resolving the recorded winner, or null when unplayed."""
    return (
        pl.when(pl.col("is_played") & pl.col("home_win").is_not_null())
        .then(
            pl.when(pl.col("home_win") == 1)
            .then(pl.col("home_team_abbrev"))
            .otherwise(pl.col("away_team_abbrev"))
        )
        .otherwise(None)
        .alias("actual_winner")
    )


def predict_games(
    df: pl.DataFrame,
    bundle: dict[str, Any],
    estimator: Any | None = None,
) -> pl.DataFrame:
    """Attach home win probability, prediction pick, confidence and correctness.

    ``estimator`` defaults to the calibrated Ridge classifier stored in the
    bundle; pass any other estimator trained on the same matrix to score it.
    """
    estimator = estimator if estimator is not None else bundle["calibrated_ridge"]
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
    probabilities = estimator.predict_proba(features)[:, 1]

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
            _actual_winner_expr(),
        ]
    )
    return result.with_columns(
        pl.when(pl.col("actual_winner").is_not_null())
        .then(pl.col("pick") == pl.col("actual_winner"))
        .otherwise(None)
        .alias("correct")
    )


def predict_games_compare(
    df: pl.DataFrame, models: dict[str, LoadedModel]
) -> pl.DataFrame:
    """Score one game day with several models and mark where they agree.

    Adds ``prob_<key>``, ``pick_<key>`` and ``correct_<key>`` per model, plus
    ``models_agree``, a consensus ``pick`` (``SPLIT`` when the models differ),
    ``confidence`` from the first model, and ``actual_winner``.
    """
    if not models:
        raise PredictorError("No models supplied for comparison.")
    primary_key = next(iter(models))

    if df.is_empty():
        extra: list[pl.Series] = []
        for key in models:
            extra.append(pl.Series(f"prob_{key}", [], dtype=pl.Float64))
            extra.append(pl.Series(f"pick_{key}", [], dtype=pl.String))
        extra.extend(
            [
                pl.Series("models_agree", [], dtype=pl.Boolean),
                pl.Series("pick", [], dtype=pl.String),
                pl.Series("confidence", [], dtype=pl.Float64),
                pl.Series("actual_winner", [], dtype=pl.String),
            ]
        )
        return df.with_columns(extra)

    features = build_feature_matrix(df, models[primary_key].bundle)
    result = df
    for key, model in models.items():
        probabilities = model.estimator.predict_proba(features)[:, 1]
        result = result.with_columns(
            pl.Series(f"prob_{key}", probabilities, dtype=pl.Float64)
        )
        result = result.with_columns(
            pl.when(pl.col(f"prob_{key}") >= 0.5)
            .then(pl.col("home_team_abbrev"))
            .otherwise(pl.col("away_team_abbrev"))
            .alias(f"pick_{key}")
        )

    agreement = pl.lit(True)
    for key in models:
        agreement = agreement & (
            pl.col(f"pick_{key}") == pl.col(f"pick_{primary_key}")
        )

    result = result.with_columns(agreement.alias("models_agree"))
    result = result.with_columns(
        [
            pl.when(pl.col("models_agree"))
            .then(pl.col(f"pick_{primary_key}"))
            .otherwise(pl.lit("SPLIT"))
            .alias("pick"),
            pl.max_horizontal(
                pl.col(f"prob_{primary_key}"),
                pl.lit(1.0) - pl.col(f"prob_{primary_key}"),
            ).alias("confidence"),
            _actual_winner_expr(),
        ]
    )
    for key in models:
        result = result.with_columns(
            pl.when(pl.col("actual_winner").is_not_null())
            .then(pl.col(f"pick_{key}") == pl.col("actual_winner"))
            .otherwise(None)
            .alias(f"correct_{key}")
        )
    return result


def _log_loss(y_true: np.ndarray, probabilities: np.ndarray) -> float:
    """Binary log loss with the same clipping used by the training script."""
    eps = 1e-15
    y = np.asarray(y_true, dtype=float)
    p = np.clip(np.asarray(probabilities, dtype=float), eps, 1.0 - eps)
    return float(-np.mean(y * np.log(p) + (1.0 - y) * np.log(1.0 - p)))


def _brier(y_true: np.ndarray, probabilities: np.ndarray) -> float:
    """Mean squared error between predicted probability and outcome."""
    y = np.asarray(y_true, dtype=float)
    p = np.asarray(probabilities, dtype=float)
    return float(np.mean((p - y) ** 2))


def backtest(models: dict[str, LoadedModel], days: int = 14) -> dict[str, Any]:
    """Score every model on the latest ``days`` played game days and compare them."""
    if days < 1:
        raise PredictorError("Backtest window must be at least one game day.")
    games = fetch_backtest_games(days)
    if games.is_empty():
        raise PredictorError(
            f"No played regular-season games found in the last {days} game days."
        )

    predictions = predict_games_compare(games, models)
    outcomes = predictions["home_win"].cast(pl.Float64).to_numpy()
    total = predictions.height

    per_model: dict[str, dict[str, Any]] = {}
    for key, model in models.items():
        probabilities = predictions[f"prob_{key}"].to_numpy()
        correct = int(predictions[f"correct_{key}"].fill_null(False).sum())
        per_model[key] = {
            "label": model.label,
            "games": total,
            "correct": correct,
            "accuracy_pct": correct / total * 100.0,
            "log_loss": _log_loss(outcomes, probabilities),
            "brier_score": _brier(outcomes, probabilities),
        }

    agree = int(predictions["models_agree"].fill_null(False).sum())
    splits = total - agree
    split_rows = predictions.filter(~pl.col("models_agree"))
    split_correct = {
        key: int(split_rows[f"correct_{key}"].fill_null(False).sum())
        for key in models
    }

    return {
        "days": int(days),
        "games": total,
        "first_date": str(predictions["game_date"].min()),
        "last_date": str(predictions["game_date"].max()),
        "models": per_model,
        "agreement": {
            "agree": agree,
            "splits": splits,
            "pct": agree / total * 100.0,
            "split_correct": split_correct,
        },
    }
