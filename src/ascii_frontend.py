"""ASCII frontend for the Bytebuddies NHL Predictor.

Run interactively from the repository root:

    uv run python src/ascii_frontend.py

Non-interactive helpers:

    uv run python src/ascii_frontend.py --list-gamedays 14
    uv run python src/ascii_frontend.py --predict 2026-11-28
    uv run python src/ascii_frontend.py --refresh quick

Setup performs the same two pipeline steps as the README:
1. ``src.bronze_ingestion.run_ingestion`` (official NHL APIs -> DuckDB bronze)
2. ``dbt run`` (bronze -> silver -> gold, creating ``gold.gold_games``)
"""

from __future__ import annotations

import argparse
import datetime as dt
import os
import shutil
import subprocess
import sys
import textwrap
from pathlib import Path

import polars as pl

REPO_ROOT = Path(__file__).resolve().parents[1]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from src import predictor  # noqa: E402  (after sys.path bootstrap)

FRAME_WIDTH = 78
RECENT_GAMEDAYS = 14
PROBABILITY_BAR_WIDTH = 18

_USE_COLOR = (
    sys.stdout.isatty()
    and os.environ.get("NO_COLOR") is None
    and os.environ.get("TERM") != "dumb"
)


def set_color(enabled: bool) -> None:
    """Force ANSI colors on/off (off by default when stdout is not a TTY)."""
    global _USE_COLOR
    _USE_COLOR = enabled


def paint(text: str, code: str) -> str:
    """Wrap text in an ANSI SGR sequence when colors are enabled."""
    if not _USE_COLOR:
        return text
    return f"\033[{code}m{text}\033[0m"


def bold(text: str) -> str:
    return paint(text, "1")


def dim(text: str) -> str:
    return paint(text, "2")


def cyan(text: str) -> str:
    return paint(text, "36")


def green(text: str) -> str:
    return paint(text, "32")


def red(text: str) -> str:
    return paint(text, "31")


def yellow(text: str) -> str:
    return paint(text, "33")


def clear_screen() -> None:
    """Clear the terminal; skipped when output is redirected."""
    if not sys.stdout.isatty():
        return
    os.system("cls" if os.name == "nt" else "clear")


def centered(text: str, width: int = FRAME_WIDTH) -> str:
    return text.center(width).rstrip()


def build_logo() -> list[str]:
    """Render a shield-shaped NHL emblem using only ASCII characters."""
    letters = [
        " _   _  _   _  _     ",
        "| \\ | || | | || |    ",
        "|  \\| || |_| || |    ",
        "| |\\  ||  _  || |    ",
        "|_| \\_||_| |_|| |___ ",
    ]
    inner_w = 34
    body_h = 7
    taper_rows = 5
    width = inner_w + 2
    height = body_h + taper_rows + 3
    grid = [[" "] * width for _ in range(height)]

    # Rounded top edge and straight side walls
    for col in range(1, width - 1):
        grid[0][col] = "_"
    grid[1][0], grid[1][width - 1] = "/", "\\"
    for row in range(2, 2 + body_h):
        grid[row][0], grid[row][width - 1] = "|", "|"

    # Tapered bottom of the shield
    left = 0
    for i in range(taper_rows):
        row = 2 + body_h + i
        left = 2 * (i + 1)
        right = width - 1 - left
        if left >= right:
            break
        grid[row][left], grid[row][right] = "\\", "/"

    bottom = height - 1
    right = width - 1 - left
    grid[bottom][left] = "\\"
    grid[bottom][right] = "/"
    for col in range(left + 1, right):
        grid[bottom][col] = "_"

    # Center the block-letter NHL wordmark inside the shield
    block_w = max(len(line.rstrip()) for line in letters)
    pad = max(0, (inner_w - block_w) // 2)
    top = 2 + (body_h - len(letters)) // 2
    for offset, line in enumerate(letters):
        clean = line.rstrip().ljust(block_w)
        for col, ch in enumerate(clean):
            grid[top + offset][1 + pad + col] = ch

    return ["".join(row).rstrip() for row in grid]


def render_header(subtitle: str | None = None) -> None:
    """Print the shield logo and title block."""
    logo = build_logo()
    logo_width = max(len(line) for line in logo)
    print(cyan("=" * FRAME_WIDTH))
    for line in logo:
        print(cyan(centered(line.ljust(logo_width))))
    print(cyan("=" * FRAME_WIDTH))
    print(bold(centered("NHL PREDICTOR")))
    print(centered("Bytebuddies - KAMK Student Project 2"))
    print(dim(centered("Leak-free ML match winner predictions with DuckDB + dbt")))
    if subtitle:
        print(cyan(centered(subtitle)))
    print(cyan("=" * FRAME_WIDTH))


def prompt(text: str) -> str:
    """Read a line from stdin; EOF or Ctrl+C behaves like a back/quit."""
    try:
        return input(text).strip()
    except (EOFError, KeyboardInterrupt):
        print()
        return "q"


def pause(text: str = "Press Enter to return to the menu ...") -> None:
    try:
        input("\n  " + dim(text))
    except (EOFError, KeyboardInterrupt):
        print()


def season_ids(today: dt.date | None = None) -> tuple[str, str, list[str]]:
    """Return (current, previous, full) NHL season ids such as ``20262027``."""
    today = today or dt.date.today()
    start_year = today.year if today.month >= 9 else today.year - 1
    current = f"{start_year}{start_year + 1}"
    previous = f"{start_year - 1}{start_year}"
    full = [f"{year}{year + 1}" for year in range(2023, start_year + 1)]
    return current, previous, full


def render_status() -> None:
    """Show data/model availability below the main menu."""
    if predictor.database_ready():
        freshness = predictor.data_freshness()
        latest = freshness["latest_game_date"] or "unknown"
        ingested = (freshness["latest_ingested_at"] or "unknown")[:19]
        print(f"  {bold('Data')}  : gold.gold_games through {latest} (ingested {ingested})")
    else:
        print(
            f"  {bold('Data')}  : "
            + yellow("feature store missing or empty - run Setup [1]")
        )

    if predictor.MODEL_PATH.is_file():
        size_kb = predictor.MODEL_PATH.stat().st_size / 1024
        print(f"  {bold('Model')} : {predictor.MODEL_PATH.name} ({size_kb:.1f} KB)")
    else:
        print(f"  {bold('Model')} : " + yellow(f"missing {predictor.MODEL_PATH}"))


def render_gameday_table(
    gamedays: list[dict[str, object]], today: dt.date | None = None
) -> None:
    """Render the recent game day list."""
    today = today or dt.date.today()
    today_iso = today.isoformat()
    print()
    print(
        "  "
        + bold(f"{'#':>2}  {'DATE':<12} {'GAMES':>5}  {'PLAYED':>6}  {'UPCOMING':>8}")
    )
    print("  " + dim("-" * 42))
    for index, day in enumerate(gamedays, start=1):
        date_text = str(day["date"])
        marker = dim("  <- today") if date_text == today_iso else ""
        print(
            f"  {index:>2}  {date_text:<12} "
            f"{int(day['games']):>5}  {int(day['played']):>6}  "
            f"{int(day['upcoming']):>8}{marker}"
        )
    print("  " + dim("-" * 42))
    print("  " + dim("PLAYED = result in gold, UPCOMING = scheduled, not played yet"))


def probability_bar(probability: float, width: int = PROBABILITY_BAR_WIDTH) -> str:
    """Render a fixed-width ASCII bar for a home win probability."""
    clamped = min(max(probability, 0.0), 1.0)
    filled = int(round(clamped * width))
    return "[" + "#" * filled + "-" * (width - filled) + "]"


def confidence_label(probability: float) -> str:
    """Classify how decisive a prediction is."""
    edge = max(probability, 1.0 - probability)
    if edge >= 0.65:
        return "STRONG"
    if edge >= 0.55:
        return "LEAN"
    return "TOSS-UP"


def render_predictions(predictions: pl.DataFrame) -> None:
    """Render the per-game prediction table for one game day."""
    print()
    print(
        "  "
        + bold(
            f"{'#':>2}  {'MATCHUP':<16} {'PICK':<5} {'HOME%':>6}  "
            f"{'HOME WIN PROBABILITY':<20}  {'CONF':<8} {'FINAL':<11}"
        )
    )
    print("  " + dim("-" * 79))

    for index, row in enumerate(predictions.to_dicts(), start=1):
        home = str(row["home_team_abbrev"])
        away = str(row["away_team_abbrev"])
        matchup = f"{away} @ {home}"
        if int(row.get("game_type") or 0) == 3:
            matchup += " (PO)"

        probability = float(row["home_win_prob"])
        pick = str(row["pick"])
        confidence = confidence_label(probability)

        if row.get("is_played") and row.get("home_score") is not None:
            score = f"{int(row['home_score'])}-{int(row['away_score'])}"
            if row.get("correct"):
                result = green("[OK]") + f"   {score}"
            else:
                result = red("[MISS]") + f" {score}"
        else:
            result = yellow(f"{'UPCOMING':<11}")

        print(
            f"  {index:>2}  {matchup:<16} {cyan(f'{pick:<5}')} "
            f"{probability * 100:>5.1f}%  {probability_bar(probability)}  "
            f"{confidence:<8} {result}"
        )
    print("  " + dim("-" * 79))
    print(
        "  "
        + dim(
            "HOME% = model probability that the home team wins; "
            "FINAL is the home-away score"
        )
    )


def render_prediction_summary(predictions: pl.DataFrame) -> None:
    """Print day-level accuracy and model metadata below the prediction table."""
    played = predictions.filter(pl.col("is_played"))
    resolved = predictions.filter(pl.col("correct").is_not_null())
    upcoming = predictions.height - played.height

    if resolved.height:
        correct = int(resolved["correct"].sum())
        accuracy = correct / resolved.height * 100
        print(
            f"  {bold('Results')}: {correct}/{resolved.height} correct "
            f"({accuracy:.1f}%) on already played games"
        )
    if upcoming:
        print(f"  {bold('Upcoming')}: {upcoming} game(s) not played yet")

    summary = predictor.model_summary()
    test_metrics = (
        summary.get("calibrated_ridge_metrics", {}).get("test", {}) if summary else {}
    )
    if test_metrics:
        accuracy_value = test_metrics.get("accuracy_pct", float("nan"))
        log_loss = test_metrics.get("log_loss", float("nan"))
        brier = test_metrics.get("brier_score", float("nan"))
        print(
            "  "
            + dim(
                f"Model: {summary.get('selected_best_model', 'unknown')} | "
                f"test accuracy {accuracy_value:.1f}% | "
                f"log loss {log_loss:.4f} | brier {brier:.4f}"
            )
        )


def _dbt_command() -> list[str] | None:
    """Locate the dbt CLI, preferring the interpreter's own virtualenv."""
    executable = "dbt.exe" if os.name == "nt" else "dbt"
    candidates = [Path(sys.executable).with_name(executable)]
    found = shutil.which(executable)
    if found:
        candidates.append(Path(found))
    for candidate in candidates:
        if candidate.is_file():
            return [str(candidate)]
    uv = shutil.which("uv")
    if uv:
        return [uv, "run", "dbt"]
    return None


def run_dbt() -> bool:
    """Run ``dbt run`` against the warehouse and report the result."""
    command = _dbt_command()
    if command is None:
        print(red("  dbt CLI not found. Install dependencies with `uv sync`."))
        return False

    project_dir = predictor.REPO_ROOT / "dbt_project"
    environment = os.environ.copy()
    environment["DBT_DUCKDB_PATH"] = str(predictor.DB_PATH)
    environment["DBT_PROFILES_DIR"] = str(project_dir)
    full_command = command
    if not _USE_COLOR:
        full_command += ["--no-use-colors"]
    full_command += ["run", "--project-dir", str(project_dir)]

    print(dim("  $ " + " ".join(full_command)))
    try:
        completed = subprocess.run(
            full_command,
            cwd=str(project_dir),
            env=environment,
            capture_output=True,
            text=True,
            timeout=3600,
        )
    except (OSError, subprocess.SubprocessError) as exc:
        print(red(f"  Could not run dbt: {exc}"))
        return False

    output = f"{completed.stdout or ''}{completed.stderr or ''}"
    for line in output.strip().splitlines()[-15:]:
        print("  " + line)
    return completed.returncode == 0


def run_setup(seasons: list[str]) -> bool:
    """Ingest NHL data, run dbt, and verify gold.gold_games."""
    clear_screen()
    render_header("Setup / refresh from the NHL API")
    print()
    print(f"  Seasons : {', '.join(seasons)}")
    print(f"  Database: {predictor.DB_PATH}")
    print()

    print(bold("[1/3] Bronze ingestion (official NHL APIs) ..."))
    try:
        from src.bronze_ingestion import run_ingestion

        run_ingestion(
            db_path=str(predictor.DB_PATH), seasons=seasons, delay=0.15
        )
    except Exception as exc:  # network, permission, or DuckDB errors
        print(red(f"  Ingestion failed: {exc}"))
        print("  Fix the error above and try Setup again.")
        return False

    print()
    print(bold("[2/3] dbt run (bronze -> silver -> gold) ..."))
    if not run_dbt():
        print(red("  dbt run failed - see the output above."))
        return False

    print()
    print(bold("[3/3] Verifying feature store ..."))
    if not predictor.database_ready():
        print(red("  gold.gold_games is still unavailable."))
        return False

    freshness = predictor.data_freshness()
    print(
        green(
            "  OK gold.gold_games is ready; latest game date "
            f"{freshness['latest_game_date'] or 'unknown'}."
        )
    )
    return True


def setup_screen() -> None:
    """Let the user choose a quick refresh or a full rebuild."""
    current, previous, full = season_ids()
    clear_screen()
    render_header("Setup / refresh from the NHL API")
    print()
    print("  Setup downloads games, team stats, and advanced percentages from")
    print("  the NHL APIs, then rebuilds the dbt models into gold.gold_games.")
    print()
    print(f"  Current season detected: {bold(current)}")
    print()
    print(
        f"  {bold('[1]')} Quick refresh - previous + current season "
        f"({previous}, {current})"
    )
    print(
        f"  {bold('[2]')} Full rebuild  - {full[0]} .. {full[-1]} "
        f"({len(full)} seasons, slow)"
    )
    print(f"  {bold('[b]')} Back")
    print()
    choice = prompt("  Setup > ").lower()

    if choice == "1":
        run_setup([previous, current])
    elif choice == "2":
        run_setup(full)
    else:
        return
    pause()


def predict_screen(game_date: str) -> None:
    """Load the model, score one game day, and show the result table."""
    clear_screen()
    render_header(f"Game day {game_date}")
    try:
        bundle = predictor.load_model()
        games = predictor.fetch_games_for_date(game_date)
    except predictor.PredictorError as exc:
        print(red(f"\n  ERROR: {exc}"))
        print("  Run Setup [1] to build the feature store.")
        pause()
        return

    if games.is_empty():
        print(yellow(f"\n  No games found for {game_date}."))
        print("  Pick another day or run Setup [1] to ingest newer seasons.")
        pause()
        return

    try:
        predictions = predictor.predict_games(games, bundle)
    except Exception as exc:  # feature mismatch or sklearn errors
        print(red(f"\n  Prediction failed: {exc}"))
        pause()
        return

    render_predictions(predictions)
    render_prediction_summary(predictions)
    pause()


def gameday_screen() -> None:
    """List recent game days and let the user pick one."""
    while True:
        clear_screen()
        render_header("Predict a game day")
        try:
            gamedays = predictor.list_recent_gamedays(RECENT_GAMEDAYS)
        except predictor.PredictorError as exc:
            print(red(f"\n  ERROR: {exc}"))
            print("  Run Setup [1] to build the feature store.")
            pause()
            return

        if not gamedays:
            print(yellow("\n  gold.gold_games has no game days - run Setup [1]."))
            pause()
            return

        render_gameday_table(gamedays)
        print()
        print(
            "  Enter a number to predict that day, "
            + bold("d")
            + " for a custom date, "
            + bold("b")
            + " to go back."
        )
        choice = prompt("  Game day > ").lower()

        if choice in ("", "b", "back", "q"):
            return
        if choice in ("d", "date"):
            raw = prompt("  Date (YYYY-MM-DD) > ")
            try:
                parsed = dt.date.fromisoformat(raw)
            except ValueError:
                print(red("  Invalid date - expected YYYY-MM-DD."))
                pause("Press Enter to continue ...")
                continue
            predict_screen(parsed.isoformat())
            continue
        if choice.isdigit() and 1 <= int(choice) <= len(gamedays):
            predict_screen(str(gamedays[int(choice) - 1]["date"]))
            continue

        print(red("  Unknown selection."))
        pause("Press Enter to continue ...")


def model_info_screen() -> None:
    """Show the selected model, training metrics, and artifact details."""
    clear_screen()
    render_header("Model info")
    summary = predictor.model_summary()
    print()

    if not summary:
        print(yellow("  artifacts/model_metadata.json not found."))
    else:
        print(
            f"  {bold('Selected model')} : "
            f"{summary.get('selected_best_model', 'n/a')}"
        )
        print(
            f"  {bold('Tree variant')}   : "
            f"{summary.get('selected_best_tree_model', 'n/a')}"
        )
        samples = summary.get("samples", {})
        if samples:
            print(
                f"  {bold('Samples')}        : train {samples.get('train', '?')}, "
                f"validation {samples.get('validation', '?')}, "
                f"test {samples.get('test', '?')}"
            )
        for split in ("validation", "test"):
            metrics = summary.get("calibrated_ridge_metrics", {}).get(split, {})
            if not metrics:
                continue
            print()
            print(f"  {bold(split.capitalize() + ' metrics')}")
            print(
                f"    log loss {metrics.get('log_loss', float('nan')):.4f} | "
                f"brier {metrics.get('brier_score', float('nan')):.4f} | "
                f"roc auc {metrics.get('roc_auc', float('nan')):.4f} | "
                f"accuracy {metrics.get('accuracy_pct', float('nan')):.1f}%"
            )

    print()
    if predictor.MODEL_PATH.is_file():
        print(
            f"  {bold('Artifact')}       : {predictor.MODEL_PATH.name} "
            f"({predictor.MODEL_PATH.stat().st_size / 1024:.1f} KB)"
        )
        try:
            bundle = predictor.load_model()
            print(
                f"  {bold('Bundle')}         : {len(bundle['num_cols'])} numeric "
                "features + team one-hot encoding"
            )
        except predictor.PredictorError as exc:
            print(red(f"  {exc}"))
    else:
        print(red(f"  Model artifact missing: {predictor.MODEL_PATH}"))

    features = summary.get("feature_columns", []) if summary else []
    if features:
        print()
        print(f"  {bold('Features')}")
        print(
            textwrap.fill(
                ", ".join(features),
                width=72,
                initial_indent="    ",
                subsequent_indent="    ",
            )
        )
    pause()


def main_menu() -> None:
    """Interactive main menu loop."""
    while True:
        clear_screen()
        render_header()
        print()
        print(f"  {bold('[1]')} Setup    - refresh bronze + gold from the NHL API")
        print(f"  {bold('[2]')} Predict  - pick a game day (past or upcoming)")
        print(f"  {bold('[3]')} Model    - artifact, metrics, and features")
        print(f"  {bold('[q]')} Quit")
        print()
        render_status()
        print()
        choice = prompt("  Menu > ").lower()

        if choice in ("1", "s", "setup"):
            setup_screen()
        elif choice in ("2", "p", "predict"):
            gameday_screen()
        elif choice in ("3", "m", "model", "info"):
            model_info_screen()
        elif choice in ("q", "quit", "exit"):
            print()
            print(dim("  Goodbye!"))
            return
        elif choice:
            print(red("  Unknown selection - use 1, 2, 3 or q."))
            pause("Press Enter to continue ...")


def print_gamedays(limit: int) -> None:
    """Non-interactive variant of the game day listing."""
    render_header(f"Game days nearest today (limit {limit})")
    try:
        gamedays = predictor.list_recent_gamedays(limit)
    except predictor.PredictorError as exc:
        print(red(f"\n  ERROR: {exc}"))
        raise SystemExit(1) from exc
    if not gamedays:
        print(yellow("\n  No game days found - run `--refresh quick` first."))
        raise SystemExit(1)
    render_gameday_table(gamedays)


def print_prediction(game_date: str) -> None:
    """Non-interactive prediction for a single game day."""
    render_header(f"Game day {game_date}")
    try:
        bundle = predictor.load_model()
        games = predictor.fetch_games_for_date(game_date)
    except predictor.PredictorError as exc:
        print(red(f"\n  ERROR: {exc}"))
        raise SystemExit(1) from exc

    if games.is_empty():
        print(yellow(f"\n  No games found for {game_date}."))
        print(dim("  Use --list-gamedays to see the available dates."))
        raise SystemExit(1)

    predictions = predictor.predict_games(games, bundle)
    render_predictions(predictions)
    render_prediction_summary(predictions)


def _iso_date(value: str) -> str:
    try:
        return dt.date.fromisoformat(value).isoformat()
    except ValueError as exc:
        raise argparse.ArgumentTypeError(
            f"invalid date {value!r}, expected YYYY-MM-DD"
        ) from exc


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="ascii_frontend",
        description="ASCII/ANSI terminal frontend for the Bytebuddies NHL predictor.",
    )
    parser.add_argument(
        "--list-gamedays",
        type=int,
        nargs="?",
        const=RECENT_GAMEDAYS,
        default=None,
        metavar="N",
        help=f"print the N game days nearest today and exit (default {RECENT_GAMEDAYS})",
    )
    parser.add_argument(
        "--predict",
        type=_iso_date,
        metavar="YYYY-MM-DD",
        help="predict a single game day non-interactively and exit",
    )
    parser.add_argument(
        "--refresh",
        choices=("quick", "full"),
        help="ingest NHL data + run dbt, then exit (quick = previous + current season)",
    )
    parser.add_argument(
        "--no-color",
        action="store_true",
        help="disable ANSI colors even on an interactive terminal",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)

    if args.no_color or not sys.stdout.isatty():
        set_color(False)

    if args.refresh:
        _, previous, full = season_ids()
        seasons = [previous, full[-1]] if args.refresh == "quick" else full
        return 0 if run_setup(seasons) else 1

    if args.list_gamedays is not None:
        if args.list_gamedays < 1:
            parser.error("--list-gamedays must be a positive integer")
        print_gamedays(args.list_gamedays)
        return 0

    if args.predict:
        print_prediction(args.predict)
        return 0

    main_menu()
    return 0


if __name__ == "__main__":
    sys.exit(main())

