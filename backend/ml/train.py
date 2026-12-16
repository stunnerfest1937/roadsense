"""Train the road-condition classifier from exported, labelled rides.

Usage (run from the backend/ folder):
    python -m ml.train data/ride1.csv data/ride2.csv ... --test data/ride5.csv

Get each CSV from  GET /export/<journey_id>.csv  (the label column comes from
the 'mark event' button presses in the app).

IMPORTANT: --test files are whole rides the model never sees in training.
Report the per-class numbers printed here, not just accuracy.
"""
import argparse

import joblib
import pandas as pd
from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import classification_report, confusion_matrix

from app.features import FEATURES, make_windows


def windows_from_csv(path):
    df = pd.read_csv(path).sort_values("t")
    ws = make_windows(df.t / 1000, df.x, df.y, df.z, df.lat, df.lon, df.speed, df.acc)
    rows = []
    for w in ws:
        # window label = the most severe label of any reading inside the window
        sel = df[(df.t / 1000 >= w["t"] - 1.0) & (df.t / 1000 < w["t"] + 1.0)]
        labs = set(sel.label)
        label = ("strong_impact" if "strong_impact" in labs
                 else "small_bump" if "small_bump" in labs else "normal")
        rows.append({**{f: w[f] for f in FEATURES}, "label": label})
    return pd.DataFrame(rows)


def load(paths):
    return pd.concat([windows_from_csv(p) for p in paths], ignore_index=True)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("train", nargs="+")
    ap.add_argument("--test", nargs="+", required=True)
    a = ap.parse_args()

    tr, te = load(a.train), load(a.test)
    print("train windows per class:\n", tr.label.value_counts(), "\n")
    print("test windows per class:\n", te.label.value_counts(), "\n")

    model = RandomForestClassifier(n_estimators=200, class_weight="balanced", random_state=0)
    model.fit(tr[FEATURES], tr.label)
    pred = model.predict(te[FEATURES])
    print(classification_report(te.label, pred, zero_division=0))
    print("confusion matrix (rows = true, cols = predicted):")
    print(confusion_matrix(te.label, pred, labels=sorted(set(te.label) | set(pred))))

    joblib.dump(model, "model.joblib")
    print("\nSaved model.joblib - restart the server to use it "
          "(delete the file to go back to the threshold rule).")
