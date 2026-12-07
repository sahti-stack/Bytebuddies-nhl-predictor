#metadata("liite-2") <liite-metatiedot>
Tämä liite esittää tuotantomallien koulutusskriptin (`scripts/train_and_save_best_model.py`) tallentaman metatietotiedoston (`artifacts/model_metadata.json`) keskeisen sisällön ja toistettavuuskomennon.

*Koulutuskomento projektin juurihakemistosta:*
```bash
uv run python scripts/train_and_save_best_model.py
```

*Tallennetut tuotantoartefaktit (`artifacts/`):*
- `best_model.joblib`: Ensisijainen tuotantopaketti (Calibrated Ridge + `SimpleImputer` + `StandardScaler` + `OneHotEncoder` + `num_cols`).
- `calibrated_ridge_pipeline.joblib`: Kalibroidun Ridge-mallin esikäsittely- ja ennustusputki.
- `xgboost_model.joblib`: Rinnakkainen XGBoost-luokittelija (`max_depth=3`, `n_estimators=100`, `learning_rate=0.05`).
- `model_metadata.json`: Arviointimetriikat ja otoskoot (alla).

#show raw.where(block: true): set text(size: 8.5pt)
#show raw.where(block: true): set par(leading: 0.5em)

```json
{
  "selected_best_model": "Calibrated Ridge Classifier (alpha=50 + Platt Sigmoid)",
  "selected_best_tree_model": "XGBoost Classifier (max_depth=3, n_estimators=100)",
  "samples": {
    "train": 3010,
    "validation": 560,
    "test": 1939
  },
  "calibrated_ridge_metrics": {
    "validation": {
      "log_loss": 0.6673,
      "brier_score": 0.2377,
      "roc_auc": 0.6111,
      "accuracy_pct": 59.46
    },
    "test": {
      "log_loss": 0.6893,
      "brier_score": 0.2479,
      "roc_auc": 0.566,
      "accuracy_pct": 54.67
    }
  },
  "xgboost_metrics": {
    "validation": {
      "log_loss": 0.6657,
      "brier_score": 0.2368,
      "roc_auc": 0.6171,
      "accuracy_pct": 57.5
    },
    "test": {
      "log_loss": 0.6885,
      "brier_score": 0.2474,
      "roc_auc": 0.5647,
      "accuracy_pct": 54.87
    }
  }
}
```
